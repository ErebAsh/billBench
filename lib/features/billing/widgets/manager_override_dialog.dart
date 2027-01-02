// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sensitive counter action requiring live Manager/Owner PIN approval (`Phase 124`).
enum ManagerOverrideAction {
  highDiscount('High Discount Override'),
  voidBill('Finalized Bill Void Override'),
  khataLimitOverride('Khata Credit Limit Override');

  const ManagerOverrideAction(this.title);

  final String title;
}

/// Request parameters describing the threshold breach needing override approval.
class ManagerOverrideRequest {
  const ManagerOverrideRequest({
    required this.action,
    required this.requestedBy,
    this.subtotalPaise,
    this.discountPaise,
    this.billNo,
    this.customerName,
    this.projectedBalancePaise,
    this.creditLimitPaise,
    this.maxDaysPastDue,
    this.riskTierLabel,
  });

  final ManagerOverrideAction action;
  final StaffActor requestedBy;
  final int? subtotalPaise;
  final int? discountPaise;
  final String? billNo;
  final String? customerName;
  final int? projectedBalancePaise;
  final int? creditLimitPaise;
  final int? maxDaysPastDue;
  final String? riskTierLabel;

  String describeRequest() {
    switch (action) {
      case ManagerOverrideAction.highDiscount:
        final discText = PaiseFormatter.format(discountPaise ?? 0);
        final subText = PaiseFormatter.format(subtotalPaise ?? 0);
        return '${requestedBy.name} (${requestedBy.role.displayLabel}, cap '
            '${requestedBy.formatDiscountCapLabel()}) requested $discText discount on $subText.';
      case ManagerOverrideAction.voidBill:
        final label = billNo == null ? 'finalized bill' : 'Bill $billNo';
        return '${requestedBy.name} (${requestedBy.role.displayLabel}) requested '
            'void/cancellation for $label.';
      case ManagerOverrideAction.khataLimitOverride:
        final who = customerName ?? 'customer';
        final proj = PaiseFormatter.format(projectedBalancePaise ?? 0);
        final limitStr = creditLimitPaise == null
            ? 'no limit'
            : 'limit ${PaiseFormatter.format(creditLimitPaise!)}';
        final daysStr = (maxDaysPastDue ?? 0) > 0
            ? ', $maxDaysPastDue days overdue'
            : '';
        final tierStr = riskTierLabel != null ? ' [$riskTierLabel]' : '';
        return '${requestedBy.name} (${requestedBy.role.displayLabel}) requested '
            'Khata credit for $who ($proj vs $limitStr$daysStr$tierStr).';
    }
  }
}

/// Verified supervisor override approval returned by [showManagerOverrideDialog].
class ManagerOverrideApproval {
  const ManagerOverrideApproval({
    required this.action,
    required this.approver,
    required this.verifiedPin,
    required this.approvedAt,
    this.reason,
  });

  final ManagerOverrideAction action;
  final StaffActor approver;
  final String verifiedPin;
  final DateTime approvedAt;
  final String? reason;

  Map<String, Object?> toAuditPayload() => <String, Object?>{
        'overrideAction': action.name,
        'approverStaffId': approver.id,
        'approverName': approver.name,
        'approverRole': approver.role.dbValue,
        if (reason != null && reason!.trim().isNotEmpty)
          'overrideReason': reason!.trim(),
        'approvedAt': approvedAt.toUtc().toIso8601String(),
      };
}

/// Pure eligibility verifier evaluating whether a candidate [StaffActor] may
/// authorize a [ManagerOverrideRequest] (`Phase 124`).
abstract final class ManagerOverrideVerifier {
  static RbacDecision verifyApprover({
    required StaffActor candidate,
    required ManagerOverrideRequest request,
  }) {
    if (!candidate.active) {
      return RbacDecision.deny(
        reason: 'Staff account "${candidate.name}" is inactive.',
      );
    }

    if (candidate.role == StaffRole.cashier) {
      return RbacDecision.deny(
        reason:
            'PIN belongs to Cashier "${candidate.name}". Manager or Owner PIN is required.',
      );
    }

    switch (request.action) {
      case ManagerOverrideAction.voidBill:
        final decision = RbacPolicy.canPerform(candidate, StaffAction.voidBill);
        if (!decision.allowed) {
          return RbacDecision.deny(
            reason:
                '${candidate.name} (${candidate.role.displayLabel}) lacks bill void permission.',
          );
        }
        return const RbacDecision.allow();

      case ManagerOverrideAction.highDiscount:
        final subtotal = request.subtotalPaise ?? 0;
        final discount = request.discountPaise ?? 0;
        final discountDecision = RbacPolicy.evaluateDiscount(
          actor: candidate,
          subtotalPaise: subtotal,
          discountPaise: discount,
        );
        if (!discountDecision.allowed) {
          return RbacDecision.deny(
            reason:
                '${candidate.name} (${candidate.role.displayLabel}, limit '
                '${candidate.formatDiscountCapLabel()}) cannot approve this discount.',
          );
        }
        return const RbacDecision.allow();

      case ManagerOverrideAction.khataLimitOverride:
        final decision = RbacPolicy.canPerform(candidate, StaffAction.viewKhata);
        if (!decision.allowed) {
          return RbacDecision.deny(
            reason:
                '${candidate.name} (${candidate.role.displayLabel}) lacks Khata override permission.',
          );
        }
        return const RbacDecision.allow();
    }
  }
}

/// Opens [ManagerOverrideDialog] and resolves with [ManagerOverrideApproval]
/// only after an authorized `Manager` or `Owner` PIN is verified live.
Future<ManagerOverrideApproval?> showManagerOverrideDialog(
  BuildContext context, {
  required ManagerOverrideRequest request,
}) {
  return showDialog<ManagerOverrideApproval>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ManagerOverrideDialog(request: request),
  );
}

/// Counter modal requiring live `Owner` or `Manager` PIN approval (`Phase 124`).
class ManagerOverrideDialog extends ConsumerStatefulWidget {
  const ManagerOverrideDialog({
    required this.request,
    super.key,
  });

  final ManagerOverrideRequest request;

  @override
  ConsumerState<ManagerOverrideDialog> createState() =>
      _ManagerOverrideDialogState();
}

class _ManagerOverrideDialogState extends ConsumerState<ManagerOverrideDialog> {
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _reasonController = TextEditingController();

  bool _verifying = false;
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinController.text.trim();
    if (pin.length < 4 || pin.length > 6) {
      setState(() => _error = 'Enter a 4 to 6 digit Manager or Owner PIN.');
      return;
    }

    setState(() {
      _verifying = true;
      _error = null;
    });

    try {
      final staffRepo = ref.read(staffRepositoryProvider);
      final shopRepo = ref.read(shopRepositoryProvider);
      final clock = ref.read(appClockProvider);

      final matchedStaff = await staffRepo.authenticateByPin(pin);
      StaffActor? candidate = matchedStaff;

      if (candidate == null) {
        final allStaff = await staffRepo.listAllStaff();
        final hasActiveStaff = allStaff.any((r) => r.active);
        if (!hasActiveStaff) {
          final shopPinOk = await shopRepo.verifyPin(pin);
          if (shopPinOk) {
            candidate = StaffActor.legacyOwner();
          }
        }
      }

      if (!mounted) return;
      if (candidate == null) {
        try {
          await ref.read(auditChainServiceProvider).recordPinFailure(
                actor: widget.request.requestedBy,
                contextLabel:
                    'manager_override.${widget.request.action.name}',
              );
        } catch (_) {
          // Best-effort audit logging if test harness omits DB overrides.
        }
        if (!mounted) return;
        setState(() {
          _verifying = false;
          _error = 'Incorrect Manager or Owner PIN.';
        });
        return;
      }

      final decision = ManagerOverrideVerifier.verifyApprover(
        candidate: candidate,
        request: widget.request,
      );
      if (!decision.allowed) {
        try {
          await ref.read(auditChainServiceProvider).recordPinFailure(
                actor: candidate,
                contextLabel:
                    'manager_override_denied.${widget.request.action.name}',
              );
        } catch (_) {
          // Best-effort audit logging if test harness omits DB overrides.
        }
        if (!mounted) return;
        setState(() {
          _verifying = false;
          _pinController.clear();
          _error = decision.denialReason ?? 'Supervisor override denied.';
        });
        return;
      }

      final cleanReason = _reasonController.text.trim();
      Navigator.of(context).pop(
        ManagerOverrideApproval(
          action: widget.request.action,
          approver: candidate,
          verifiedPin: pin,
          approvedAt: clock.now(),
          reason: cleanReason.isEmpty ? null : cleanReason,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = 'Unable to verify supervisor PIN. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      key: const ValueKey<String>('manager_override_dialog'),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: <Widget>[
          const Icon(Icons.verified_user_outlined, color: AppColors.warning),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              widget.request.action.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.warningBorder),
              ),
              child: Text(
                widget.request.describeRequest(),
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('manager_override_pin_field'),
              controller: _pinController,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: 'Manager / Owner PIN *',
                hintText: '4–6 digits',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => unawaited(_submit()),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('manager_override_reason_field'),
              controller: _reasonController,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Approval Reason (Optional)',
                hintText: 'e.g. Damaged pack discount',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                key: const ValueKey<String>('manager_override_error_text'),
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('manager_override_cancel_btn'),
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
          key: const ValueKey<String>('manager_override_approve_btn'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              AppTokens.minTouchTarget,
              AppTokens.minTouchTarget,
            ),
          ),
          onPressed: _verifying ? null : () => unawaited(_submit()),
          child: _verifying
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textOnAccent,
                  ),
                )
              : const Text('Approve'),
        ),
      ],
    );
  }
}
