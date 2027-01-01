// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 220,
            child: IgnorePointer(
              child: CustomPaint(painter: _StaffHeaderWavePainter()),
            ),
          ),
          const Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 96,
            child: IgnorePointer(
              child: CustomPaint(painter: _StaffBottomWavePainter()),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 58,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceXs,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'Back',
                          constraints: const BoxConstraints(
                            minWidth: AppTokens.minTouchTarget,
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.primary,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceXs),
                        Expanded(
                          child: Text(
                            'Staff & Roles',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 22,
                                  color: AppColors.primary,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: staffAsync.when(
                    loading: () => const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.primary),
                    ),
                    error: (Object err, StackTrace _) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppTokens.screenMargin),
                        child: Text('Could not load staff profiles: $err'),
                      ),
                    ),
                    data: (List<StaffProfileRow> profiles) {
                      final activeProfiles = profiles
                          .where((p) => p.active)
                          .toList(growable: false);

                      return ListView(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.screenMargin,
                          0,
                          AppTokens.screenMargin,
                          AppTokens.spaceXl,
                        ),
                        children: <Widget>[
                          // Intro subtitle + team-gear illustration.
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  'Manage staff accounts, roles and access permissions.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: AppColors.bodyText,
                                        fontSize: 13.5,
                                        height: 1.35,
                                      ),
                                ),
                              ),
                              const SizedBox(width: AppTokens.spaceMd),
                              const SizedBox(
                                width: 68,
                                height: 54,
                                child: CustomPaint(
                                  painter: _TeamGearIconPainter(),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                          _ActiveStaffCard(
                            effectiveActor: effectiveActor,
                            explicitlySignedIn: activeStaff != null,
                            canSwitch: activeProfiles.isNotEmpty,
                            onSwitchStaff: () => unawaited(
                              _openSwitchStaffDialog(
                                context,
                                ref,
                                activeProfiles,
                              ),
                            ),
                            onSignOutToDefault: () {
                              ref.read(activeStaffProvider.notifier).clear();
                              ScaffoldMessenger.of(context)
                                ..clearSnackBars()
                                ..showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Returned to Shop Owner session.',
                                    ),
                                  ),
                                );
                            },
                          ),
                          if (!canManage) ...<Widget>[
                            const SizedBox(height: AppTokens.cardGap),
                            Container(
                              key: const ValueKey<String>(
                                'staff_manage_restricted_banner',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.spaceMd,
                                vertical: AppTokens.spaceSm + 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warningSoft,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.warningBorder,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const Padding(
                                    padding: EdgeInsets.only(top: 1),
                                    child: Icon(
                                      Icons.info_outline_rounded,
                                      color: AppColors.warning,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: AppTokens.spaceSm + 2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          'Signed in as ${effectiveActor.name} (${effectiveActor.role.displayLabel}).',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                color: AppColors.warning,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                              ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          'Only an Owner can create or edit staff permissions.',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: AppColors.bodyText,
                                                fontSize: 12.5,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: AppTokens.spaceLg),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  'Team Profiles (${profiles.length})',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 17,
                                        color: AppColors.primary,
                                      ),
                                ),
                              ),
                              if (canManage)
                                ElevatedButton.icon(
                                  key: const ValueKey<String>('staff_add_btn'),
                                  onPressed: () => unawaited(
                                    _openStaffEditor(
                                      context,
                                      ref,
                                      actingActor: effectiveActor,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    minimumSize: const Size(
                                      0,
                                      AppTokens.minTouchTarget,
                                    ),
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppTokens.spaceMd + 2,
                                    ),
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: AppColors.textOnAccent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppTokens.radiusMd,
                                      ),
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Add Staff'),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                          if (profiles.isEmpty)
                            Container(
                              key: const ValueKey<String>('staff_empty_state'),
                              padding: const EdgeInsets.all(AppTokens.spaceLg),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusLg,
                                ),
                                border:
                                    Border.all(color: AppColors.borderSubtle),
                              ),
                              child: Text(
                                'No separate cashier or manager profiles configured yet. '
                                'Add staff members to enforce role caps and PIN switching.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: AppColors.textSecondary),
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
                              const SizedBox(height: AppTokens.spaceSm + 2),
                            ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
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
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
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
    final switched = await showModalBottomSheet<StaffActor>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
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
      padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
      decoration: BoxDecoration(
        color: const Color(0xFFECF2E3),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.badge_outlined,
                color: AppColors.primary,
                size: 26,
              ),
              const SizedBox(width: AppTokens.spaceSm + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Active Counter User',
                      style: textTheme.labelMedium?.copyWith(
                        color: AppColors.secondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      '${effectiveActor.name} (${effectiveActor.role.displayLabel})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 16.5,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              _RoleChip(role: effectiveActor.role),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          // 4-column permission stats bar.
          Container(
            padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceSm + 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F9F1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: <Widget>[
                  _StatCell(
                    icon: Icons.local_offer_outlined,
                    label: 'Discount',
                    value: effectiveActor.formatDiscountCapLabel(),
                  ),
                  const VerticalDivider(
                    width: 1,
                    color: AppColors.borderSubtle,
                  ),
                  _StatCell(
                    icon: Icons.receipt_long_outlined,
                    label: 'Void',
                    value: effectiveActor.canVoidBill ? 'Yes' : 'No',
                  ),
                  const VerticalDivider(
                    width: 1,
                    color: AppColors.borderSubtle,
                  ),
                  _StatCell(
                    icon: Icons.people_outline_rounded,
                    label: 'Khata',
                    value: effectiveActor.canViewKhata ? 'Yes' : 'No',
                  ),
                  const VerticalDivider(
                    width: 1,
                    color: AppColors.borderSubtle,
                  ),
                  _StatCell(
                    icon: Icons.layers_outlined,
                    label: 'Cost',
                    value: effectiveActor.canViewCost ? 'Yes' : 'No',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            children: <Widget>[
              Expanded(
                child: ElevatedButton.icon(
                  key: const ValueKey<String>('staff_switch_btn'),
                  onPressed: canSwitch ? onSwitchStaff : null,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, AppTokens.minTouchTarget),
                    elevation: 0,
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textOnAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text(
                    'Switch Staff (PIN)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (explicitlySignedIn) ...<Widget>[
                const SizedBox(width: AppTokens.spaceSm + 2),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('staff_reset_owner_btn'),
                    onPressed: onSignOutToDefault,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.minTouchTarget),
                      backgroundColor: AppColors.surface,
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primaryBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                    label: const Text(
                      'Owner Mode',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.primary,
              fontWeight: FontWeight.w700,
            ),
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
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5EDD9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.person_outline_rounded,
                  size: 24,
                  color: profile.active
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                        color: profile.active
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Max discount: ${actor.formatDiscountCapLabel()}'
                      '${profile.active ? '' : ' • Inactive'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              _RoleChip(role: role),
              if (canManage) ...<Widget>[
                IconButton(
                  key: ValueKey<String>('staff_edit_btn_${profile.id}'),
                  tooltip: 'Edit profile',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: AppColors.primary,
                  ),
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
                    size: 20,
                    color: AppColors.primary,
                  ),
                  onPressed: onToggleActive,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm + 2),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _PermissionBadge(
                label: 'Void Bill',
                allowed: profile.canVoidBill,
              ),
              _PermissionBadge(label: 'Khata', allowed: profile.canViewKhata),
              _PermissionBadge(
                label: 'Cost View',
                allowed: profile.canViewCost,
              ),
              _PermissionBadge(
                label: 'Price Edit',
                allowed: profile.canEditPrices,
              ),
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
          const Color(0xFFDEE8CF),
          AppColors.primaryBorder,
          AppColors.primary,
        ),
      StaffRole.manager => (
          AppColors.warningSoft,
          AppColors.warningBorder,
          AppColors.warning,
        ),
      StaffRole.cashier => (
          const Color(0xFFE9EDE4),
          AppColors.border,
          AppColors.bodyText,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: border),
      ),
      child: Text(
        role.displayLabel.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 10.5,
              letterSpacing: 0.3,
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: allowed ? const Color(0xFFE5EDD9) : const Color(0xFFF1F4EF),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(
          color: allowed ? AppColors.primaryBorder : AppColors.borderSubtle,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            allowed ? Icons.check_rounded : Icons.close_rounded,
            size: 13,
            color: allowed ? AppColors.primary : AppColors.textSecondary,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: allowed ? AppColors.primary : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
          ),
        ],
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
  bool _obscurePin = true;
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      key: const ValueKey<String>('staff_switch_dialog'),
      top: false,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
        child: Stack(
          children: <Widget>[
            const Positioned(
              top: 0,
              right: 0,
              width: 170,
              height: 100,
              child: IgnorePointer(
                child: CustomPaint(painter: _StaffSheetWavePainter()),
              ),
            ),
            const Positioned(
              bottom: 0,
              left: 0,
              width: 150,
              height: 70,
              child: IgnorePointer(
                child: CustomPaint(painter: _StaffBottomWavePainter()),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTokens.screenMargin + 2,
                AppTokens.spaceSm + 2,
                AppTokens.screenMargin + 2,
                AppTokens.screenMargin + bottomInset,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Row(
                      children: <Widget>[
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5EDD9),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.swap_horiz_rounded,
                            color: AppColors.primary,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceMd + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Switch Counter Staff',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 20,
                                      color: AppColors.primary,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                "Sign in with another staff member's PIN.",
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceLg + 2),
                    // Staff Member Dropdown with external person icon.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.only(
                            top: 30,
                            right: AppTokens.spaceMd,
                          ),
                          child: Icon(
                            Icons.person_outline_rounded,
                            size: 22,
                            color: AppColors.primary,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'Staff Member',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<int>(
                                key: const ValueKey<String>(
                                  'staff_switch_dropdown',
                                ),
                                initialValue: _selectedStaffId,
                                isExpanded: true,
                                dropdownColor: AppColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  color: AppColors.primary,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: AppColors.surface,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: AppTokens.spaceMd + 2,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.secondary,
                                      width: 1.7,
                                    ),
                                  ),
                                ),
                                items: <DropdownMenuItem<int>>[
                                  for (final p in widget.profiles)
                                    DropdownMenuItem<int>(
                                      value: p.id,
                                      child: Text(
                                        '${p.name} (${StaffRole.fromDbValue(p.role).displayLabel})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primary,
                                        ),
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
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceMd + 2),
                    // Staff PIN input with external lock icon + eye toggle.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.only(
                            top: 30,
                            right: AppTokens.spaceMd,
                          ),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 22,
                            color: AppColors.primary,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'Staff PIN (4–6 digits)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                key: const ValueKey<String>(
                                  'staff_switch_pin_field',
                                ),
                                controller: _pinController,
                                obscureText: _obscurePin,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.bodyText,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: AppColors.surface,
                                  counterText: '',
                                  hintText: 'Enter staff PIN',
                                  errorText: _error,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: AppTokens.spaceMd + 2,
                                    vertical: 13,
                                  ),
                                  suffixIcon: IconButton(
                                    onPressed: () => setState(
                                      () => _obscurePin = !_obscurePin,
                                    ),
                                    tooltip: _obscurePin
                                        ? 'Show PIN'
                                        : 'Hide PIN',
                                    icon: Icon(
                                      _obscurePin
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 20,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    borderSide: const BorderSide(
                                      color: AppColors.secondary,
                                      width: 1.7,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceLg + 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          flex: 4,
                          child: OutlinedButton(
                            onPressed: _verifying
                                ? null
                                : () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 50),
                              backgroundColor: AppColors.surface,
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceMd),
                        Expanded(
                          flex: 5,
                          child: ElevatedButton.icon(
                            key: const ValueKey<String>(
                              'staff_switch_confirm_btn',
                            ),
                            onPressed:
                                _verifying ? null : () => unawaited(_submit()),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 50),
                              elevation: 0,
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.textOnAccent,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            icon: _verifying
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: AppColors.textOnAccent,
                                    ),
                                  )
                                : const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 19,
                                  ),
                            label: const Text('Sign In'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffHeaderWavePainter extends CustomPainter {
  const _StaffHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(w * 0.35, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.85)
      ..quadraticBezierTo(w * 0.65, h * 0.45, w * 0.35, h * 0.42)
      ..quadraticBezierTo(w * 0.25, h * 0.22, w * 0.35, 0)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.cream.withValues(alpha: 0.7),
    );

    final inner = Path()
      ..moveTo(w * 0.62, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.6)
      ..quadraticBezierTo(w * 0.78, h * 0.35, w * 0.62, 0)
      ..close();
    canvas.drawPath(
      inner,
      Paint()..color = AppColors.accent.withValues(alpha: 0.28),
    );
  }

  @override
  bool shouldRepaint(covariant _StaffHeaderWavePainter oldDelegate) => false;
}

class _StaffBottomWavePainter extends CustomPainter {
  const _StaffBottomWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(0, h * 0.3)
      ..quadraticBezierTo(w * 0.3, h * 0.78, w * 0.65, h * 0.85)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.accent.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(covariant _StaffBottomWavePainter oldDelegate) => false;
}

class _StaffSheetWavePainter extends CustomPainter {
  const _StaffSheetWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.15, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.92)
      ..quadraticBezierTo(w * 0.55, h * 0.45, w * 0.15, 0)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = AppColors.cream.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant _StaffSheetWavePainter oldDelegate) => false;
}

class _TeamGearIconPainter extends CustomPainter {
  const _TeamGearIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = const Color(0xFF4C7740);
    final sideFill = Paint()..color = const Color(0xFF7B9E6B);

    // Left silhouette.
    canvas.drawCircle(const Offset(16, 20), 6.5, sideFill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(6, 28, 20, 14),
        const Radius.circular(8),
      ),
      sideFill,
    );

    // Right silhouette.
    canvas.drawCircle(const Offset(46, 20), 6.5, sideFill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(36, 28, 20, 14),
        const Radius.circular(8),
      ),
      sideFill,
    );

    // Center silhouette.
    canvas.drawCircle(const Offset(31, 14), 8.5, fill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(16, 25, 30, 18),
        const Radius.circular(10),
      ),
      fill,
    );

    // Gear badge (bottom-right).
    const gc = Offset(52, 40);
    canvas.drawCircle(gc, 9.5, Paint()..color = AppColors.background);
    canvas.drawCircle(gc, 7.5, Paint()..color = const Color(0xFF2E5132));
    canvas.drawCircle(gc, 3.2, Paint()..color = AppColors.background);
  }

  @override
  bool shouldRepaint(covariant _TeamGearIconPainter oldDelegate) => false;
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
  bool _obscurePin = true;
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
    return SettingsSheetScaffold(
      icon: isEdit ? Icons.edit_outlined : Icons.person_add_alt_1_rounded,
      title: isEdit ? 'Edit Staff Member' : 'New Staff Member',
      subtitle: 'Configure role, discount limit & personal counter PIN.',
      error: _error,
      cancelKey: const ValueKey<String>('staff_editor_close_btn'),
      cancelLabel: 'Cancel',
      onCancel: () => Navigator.of(context).pop(),
      confirmKey: const ValueKey<String>('staff_editor_save_btn'),
      confirmLabel: isEdit ? 'Save Changes' : 'Create Profile',
      confirmLoading: _saving,
      onConfirm: () => unawaited(_save()),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('staff_editor_name_field'),
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Full Name *',
              hintText: 'e.g. Suresh Verma',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Text(
            'Role',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppTokens.spaceXs + 2),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              for (final role in StaffRole.values)
                ChoiceChip(
                  key: ValueKey<String>('staff_role_${role.dbValue}'),
                  label: Text(role.displayLabel),
                  selected: _role == role,
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: _role == role
                        ? AppColors.textOnAccent
                        : AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                  checkmarkColor: AppColors.textOnAccent,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: _role == role ? AppColors.primary : AppColors.border,
                  ),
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
                  obscureText: _obscurePin,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: isEdit ? 'New PIN (Opt.)' : 'Staff PIN *',
                    counterText: '',
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePin = !_obscurePin),
                      tooltip: _obscurePin ? 'Show PIN' : 'Hide PIN',
                      icon: Icon(
                        _obscurePin
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          SettingsSurfaceCard(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  key: const ValueKey<String>('staff_switch_void'),
                  dense: true,
                  title: const Text('Can void / cancel finalized bills'),
                  value: _canVoidBill,
                  onChanged: (bool v) => setState(() => _canVoidBill = v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('staff_switch_khata'),
                  dense: true,
                  title: const Text('Can view Khata credit ledgers'),
                  value: _canViewKhata,
                  onChanged: (bool v) => setState(() => _canViewKhata = v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('staff_switch_cost'),
                  dense: true,
                  title: const Text('Can view wholesale cost & margins'),
                  value: _canViewCost,
                  onChanged: (bool v) => setState(() => _canViewCost = v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('staff_switch_prices'),
                  dense: true,
                  title: const Text('Can edit catalog selling prices'),
                  value: _canEditPrices,
                  onChanged: (bool v) => setState(() => _canEditPrices = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
