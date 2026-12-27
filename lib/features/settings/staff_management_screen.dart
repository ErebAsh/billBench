// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Multi-cashier & role-based access management console (`Phase 122`).
///
/// Allows `Owner` profiles to create/edit `Owner`, `Manager`, and `Cashier`
/// accounts with salted PINs and per-action caps, and allows any user at the
/// counter to switch active staff by entering their personal PIN.
class StaffManagementScreen extends ConsumerWidget {
  const StaffManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffAsync = ref.watch(allStaffProvider);
    final activeStaff = ref.watch(activeStaffProvider);
    final effectiveActor = ref.watch(effectiveStaffActorProvider);
    final canManage =
        RbacPolicy.canPerform(effectiveActor, StaffAction.manageStaff).allowed;

    return AppShell(
      title: 'Staff & Roles',
      useScreenPadding: false,
      bottomCta: canManage
          ? CounterButton.primaryCta(
              key: const ValueKey<String>('staff_add_btn'),
              label: 'Add Staff Member',
              icon: Icons.person_add_alt_1,
              onPressed: () => unawaited(
                _openStaffEditor(context, ref, actingActor: effectiveActor),
              ),
            )
          : null,
      body: staffAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Text('Could not load staff profiles: $err'),
          ),
        ),
        data: (List<StaffProfileRow> profiles) {
          final activeProfiles =
              profiles.where((p) => p.active).toList(growable: false);

          return ListView(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            children: <Widget>[
              _ActiveStaffCard(
                effectiveActor: effectiveActor,
                explicitlySignedIn: activeStaff != null,
                canSwitch: activeProfiles.isNotEmpty,
                onSwitchStaff: () => unawaited(
                  _openSwitchStaffDialog(context, ref, activeProfiles),
                ),
                onSignOutToDefault: () {
                  ref.read(activeStaffProvider.notifier).clear();
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Returned to Shop Owner session.'),
                      ),
                    );
                },
              ),
              if (!canManage) ...<Widget>[
                const SizedBox(height: AppTokens.cardGap),
                Container(
                  key: const ValueKey<String>('staff_manage_restricted_banner'),
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Text(
                    'Signed in as ${effectiveActor.name} (${effectiveActor.role.displayLabel}). '
                    'Only an Owner can create or edit staff permissions.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceLg),
              Text(
                'Team Profiles (${profiles.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppTokens.spaceSm),
              if (profiles.isEmpty)
                Container(
                  key: const ValueKey<String>('staff_empty_state'),
                  padding: const EdgeInsets.all(AppTokens.spaceLg),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Text(
                    'No separate cashier or manager profiles configured yet. '
                    'Add staff members to enforce role caps and PIN switching.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                )
              else
                for (final row in profiles) ...<Widget>[
                  _StaffProfileCard(
                    profile: row,
                    canManage: canManage,
                    onEdit: () => unawaited(
                      _openStaffEditor(
                        context,
                        ref,
                        actingActor: effectiveActor,
                        existing: row,
                      ),
                    ),
                    onToggleActive: () => unawaited(
                      _toggleStaffActive(
                        context,
                        ref,
                        row: row,
                        actingActor: effectiveActor,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _openStaffEditor(
    BuildContext context,
    WidgetRef ref, {
    required StaffActor actingActor,
    StaffProfileRow? existing,
  }) async {
    final saved = await showModalBottomSheet<StaffProfileRow>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _StaffEditorSheet(
        actingActor: actingActor,
        existing: existing,
      ),
    );
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text('Saved staff profile "${saved.name}".')),
        );
    }
  }

  Future<void> _openSwitchStaffDialog(
    BuildContext context,
    WidgetRef ref,
    List<StaffProfileRow> activeProfiles,
  ) async {
    final switched = await showDialog<StaffActor>(
      context: context,
      builder: (_) => _StaffSwitchPinDialog(profiles: activeProfiles),
    );
    if (switched != null && context.mounted) {
      ref.read(activeStaffProvider.notifier).signIn(switched);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Switched active user to ${switched.name} (${switched.role.displayLabel}).',
            ),
          ),
        );
    }
  }

  Future<void> _toggleStaffActive(
    BuildContext context,
    WidgetRef ref, {
    required StaffProfileRow row,
    required StaffActor actingActor,
  }) async {
    try {
      await ref.read(staffRepositoryProvider).upsertStaff(
            StaffUpsertInput(
              id: row.id,
              name: row.name,
              role: StaffRole.fromDbValue(row.role),
              maxDiscountBps: row.maxDiscountBps,
              canVoidBill: row.canVoidBill,
              canViewKhata: row.canViewKhata,
              canViewCost: row.canViewCost,
              canManageStaff: row.canManageStaff,
              canEditPrices: row.canEditPrices,
              active: !row.active,
            ),
            actingActor: actingActor,
          );
    } on AppFailure catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _ActiveStaffCard extends StatelessWidget {
  const _ActiveStaffCard({
    required this.effectiveActor,
    required this.explicitlySignedIn,
    required this.canSwitch,
    required this.onSwitchStaff,
    required this.onSignOutToDefault,
  });

  final StaffActor effectiveActor;
  final bool explicitlySignedIn;
  final bool canSwitch;
  final VoidCallback onSwitchStaff;
  final VoidCallback onSignOutToDefault;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('staff_active_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.badge_outlined, color: AppColors.primary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Active Counter User',
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      '${effectiveActor.name} (${effectiveActor.role.displayLabel})',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              _RoleChip(role: effectiveActor.role),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            'Discount limit: ${effectiveActor.formatDiscountCapLabel()} • '
            'Void: ${effectiveActor.canVoidBill ? "Yes" : "No"} • '
            'Khata: ${effectiveActor.canViewKhata ? "Yes" : "No"} • '
            'Cost: ${effectiveActor.canViewCost ? "Yes" : "No"}',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: <Widget>[
              CounterButton(
                key: const ValueKey<String>('staff_switch_btn'),
                label: 'Switch Staff (PIN)',
                icon: Icons.swap_horiz,
                variant: CounterButtonVariant.secondary,
                onPressed: canSwitch ? onSwitchStaff : null,
              ),
              if (explicitlySignedIn)
                CounterButton(
                  key: const ValueKey<String>('staff_reset_owner_btn'),
                  label: 'Owner Mode',
                  variant: CounterButtonVariant.tonal,
                  onPressed: onSignOutToDefault,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StaffProfileCard extends StatelessWidget {
  const _StaffProfileCard({
    required this.profile,
    required this.canManage,
    required this.onEdit,
    required this.onToggleActive,
  });

  final StaffProfileRow profile;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final actor = StaffRepository.toActor(profile);
    final role = actor.role;

    return Container(
      key: ValueKey<String>('staff_card_${profile.id}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: profile.active ? AppColors.surface : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      profile.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: profile.active
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      'Max discount: ${actor.formatDiscountCapLabel()}'
                      '${profile.active ? '' : ' • Inactive'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              _RoleChip(role: role),
              if (canManage) ...<Widget>[
                IconButton(
                  key: ValueKey<String>('staff_edit_btn_${profile.id}'),
                  tooltip: 'Edit profile',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: onEdit,
                ),
                IconButton(
                  key: ValueKey<String>('staff_toggle_btn_${profile.id}'),
                  tooltip: profile.active ? 'Deactivate' : 'Reactivate',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: Icon(
                    profile.active
                        ? Icons.person_off_outlined
                        : Icons.person_outlined,
                  ),
                  onPressed: onToggleActive,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              _PermissionBadge(label: 'Void Bill', allowed: profile.canVoidBill),
              _PermissionBadge(label: 'Khata', allowed: profile.canViewKhata),
              _PermissionBadge(label: 'Cost View', allowed: profile.canViewCost),
              _PermissionBadge(label: 'Price Edit', allowed: profile.canEditPrices),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.role});

  final StaffRole role;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg) = switch (role) {
      StaffRole.owner => (
          AppColors.primarySoft,
          AppColors.primaryBorder,
          AppColors.primary,
        ),
      StaffRole.manager => (
          AppColors.warningSoft,
          AppColors.warningBorder,
          AppColors.warning,
        ),
      StaffRole.cashier => (
          AppColors.surfaceMuted,
          AppColors.border,
          AppColors.textSecondary,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: border),
      ),
      child: Text(
        role.displayLabel.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _PermissionBadge extends StatelessWidget {
  const _PermissionBadge({
    required this.label,
    required this.allowed,
  });

  final String label;
  final bool allowed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: allowed ? AppColors.primarySoft : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: allowed ? AppColors.primaryBorder : AppColors.borderSubtle,
        ),
      ),
      child: Text(
        '${allowed ? "✓" : "✕"} $label',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: allowed ? AppColors.primary : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _StaffSwitchPinDialog extends ConsumerStatefulWidget {
  const _StaffSwitchPinDialog({required this.profiles});

  final List<StaffProfileRow> profiles;

  @override
  ConsumerState<_StaffSwitchPinDialog> createState() =>
      _StaffSwitchPinDialogState();
}

class _StaffSwitchPinDialogState extends ConsumerState<_StaffSwitchPinDialog> {
  final TextEditingController _pinController = TextEditingController();
  late int _selectedStaffId;
  bool _verifying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedStaffId = widget.profiles.first.id;
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _verifying = true;
      _error = null;
    });
    final actor = await ref.read(staffRepositoryProvider).verifyStaffPin(
          staffId: _selectedStaffId,
          pin: _pinController.text,
        );
    if (!mounted) return;
    if (actor == null) {
      setState(() {
        _verifying = false;
        _error = 'Incorrect staff PIN or inactive account.';
      });
      return;
    }
    Navigator.of(context).pop(actor);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('staff_switch_dialog'),
      title: const Text('Switch Counter Staff'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DropdownButtonFormField<int>(
              key: const ValueKey<String>('staff_switch_dropdown'),
              initialValue: _selectedStaffId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Staff Member'),
              items: <DropdownMenuItem<int>>[
                for (final p in widget.profiles)
                  DropdownMenuItem<int>(
                    value: p.id,
                    child: Text(
                      '${p.name} (${StaffRole.fromDbValue(p.role).displayLabel})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (int? id) {
                if (id != null) {
                  setState(() {
                    _selectedStaffId = id;
                    _error = null;
                  });
                }
              },
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('staff_switch_pin_field'),
              controller: _pinController,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(
                labelText: 'Staff PIN (4–6 digits)',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: _verifying ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('staff_switch_confirm_btn'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: _verifying ? null : () => unawaited(_submit()),
          child: const Text('Sign In'),
        ),
      ],
    );
  }
}

class _StaffEditorSheet extends ConsumerStatefulWidget {
  const _StaffEditorSheet({
    required this.actingActor,
    this.existing,
  });

  final StaffActor actingActor;
  final StaffProfileRow? existing;

  @override
  ConsumerState<_StaffEditorSheet> createState() => _StaffEditorSheetState();
}

class _StaffEditorSheetState extends ConsumerState<_StaffEditorSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _discountPctController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();

  StaffRole _role = StaffRole.cashier;
  bool _canVoidBill = false;
  bool _canViewKhata = false;
  bool _canViewCost = false;
  bool _canEditPrices = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _nameController.text = existing.name;
      _role = StaffRole.fromDbValue(existing.role);
      _discountPctController.text = '${existing.maxDiscountBps ~/ 100}';
      _canVoidBill = existing.canVoidBill;
      _canViewKhata = existing.canViewKhata;
      _canViewCost = existing.canViewCost;
      _canEditPrices = existing.canEditPrices;
    } else {
      _applyRoleDefaults(StaffRole.cashier);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _discountPctController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  void _applyRoleDefaults(StaffRole role) {
    final defaults = StaffActor.roleDefaults(role: role);
    setState(() {
      _role = role;
      _discountPctController.text = '${defaults.maxDiscountBps ~/ 100}';
      _canVoidBill = defaults.canVoidBill;
      _canViewKhata = defaults.canViewKhata;
      _canViewCost = defaults.canViewCost;
      _canEditPrices = defaults.canEditPrices;
      _error = null;
    });
  }

  Future<void> _save() async {
    final pct = int.tryParse(_discountPctController.text.trim());
    if (pct == null || pct < 0 || pct > 100) {
      setState(() => _error = 'Enter whole discount % cap between 0 and 100.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final saved = await ref.read(staffRepositoryProvider).upsertStaff(
            StaffUpsertInput(
              id: widget.existing?.id,
              name: _nameController.text,
              role: _role,
              pin: _pinController.text,
              maxDiscountBps: pct * 100,
              canVoidBill: _canVoidBill,
              canViewKhata: _canViewKhata,
              canViewCost: _canViewCost,
              canManageStaff: _role == StaffRole.owner,
              canEditPrices: _canEditPrices,
              active: widget.existing?.active ?? true,
            ),
            actingActor: widget.actingActor,
          );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        MediaQuery.viewInsetsOf(context).bottom + AppTokens.screenMargin,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    isEdit ? 'Edit Staff Member' : 'New Staff Member',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('staff_editor_close_btn'),
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('staff_editor_name_field'),
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Full Name *',
                hintText: 'e.g. Suresh Verma',
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                for (final role in StaffRole.values)
                  ChoiceChip(
                    key: ValueKey<String>('staff_role_${role.dbValue}'),
                    label: Text(role.displayLabel),
                    selected: _role == role,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => _applyRoleDefaults(role),
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('staff_editor_discount_field'),
                    controller: _discountPctController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Max Discount %',
                      suffixText: '%',
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('staff_editor_pin_field'),
                    controller: _pinController,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: InputDecoration(
                      labelText: isEdit ? 'New PIN (Opt.)' : 'Staff PIN *',
                      counterText: '',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            SwitchListTile(
              key: const ValueKey<String>('staff_switch_void'),
              title: const Text('Can void / cancel finalized bills'),
              value: _canVoidBill,
              onChanged: (bool v) => setState(() => _canVoidBill = v),
            ),
            SwitchListTile(
              key: const ValueKey<String>('staff_switch_khata'),
              title: const Text('Can view Khata credit ledgers'),
              value: _canViewKhata,
              onChanged: (bool v) => setState(() => _canViewKhata = v),
            ),
            SwitchListTile(
              key: const ValueKey<String>('staff_switch_cost'),
              title: const Text('Can view wholesale cost & margins'),
              value: _canViewCost,
              onChanged: (bool v) => setState(() => _canViewCost = v),
            ),
            SwitchListTile(
              key: const ValueKey<String>('staff_switch_prices'),
              title: const Text('Can edit catalog selling prices'),
              value: _canEditPrices,
              onChanged: (bool v) => setState(() => _canEditPrices = v),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            CounterButton.primaryCta(
              key: const ValueKey<String>('staff_editor_save_btn'),
              label: isEdit ? 'Save Changes' : 'Create Staff Profile',
              icon: Icons.check,
              isLoading: _saving,
              onPressed: () => unawaited(_save()),
            ),
          ],
        ),
      ),
    );
  }
}
