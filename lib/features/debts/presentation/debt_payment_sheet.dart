import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/domain/account_model.dart';
import '../../auth/data/auth_repository.dart';
import '../data/debts_repository.dart';

final _debtPaymentsProvider =
    FutureProvider.family<List<DebtPaymentRecord>, ({String id, String currency})>((ref, args) {
  return ref.watch(debtsRepositoryProvider).fetchPayments(args.id, args.currency);
});

final _debtAllocationsProvider =
    FutureProvider.family<List<DebtAllocationRecord>, String>((ref, debtId) {
  return ref.watch(debtsRepositoryProvider).fetchAllocations(debtId);
});

enum DebtSheetMode { payment, addMore, schedule }

class _SplitLeg {
  _SplitLeg({this.accountId, String amount = ''})
      : amountCtrl = TextEditingController(text: amount);
  String? accountId;
  final TextEditingController amountCtrl;
  void dispose() => amountCtrl.dispose();
}

class DebtPaymentSheet extends ConsumerStatefulWidget {
  const DebtPaymentSheet({
    super.key,
    required this.debt,
    this.initialMode,
  });

  final DebtRecord debt;
  final DebtSheetMode? initialMode;

  @override
  ConsumerState<DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends ConsumerState<DebtPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _remAmountCtrl = TextEditingController();
  final _remNoteCtrl = TextEditingController();
  late DebtSheetMode _mode;
  String? _accountId;
  DateTime _entryDate = DateTime.now();
  DateTime? _dueDate;
  DateTime _remDate = DateTime.now().add(const Duration(days: 7));
  TimeOfDay _remTime = const TimeOfDay(hour: 10, minute: 0);
  bool _splitMode = false;
  final List<_SplitLeg> _splitLegs = [];
  bool _saving = false;
  bool _savingReminder = false;
  String? _error;

  bool get _canPay =>
      widget.debt.status != DebtStatus.settled && widget.debt.status != DebtStatus.cancelled;
  bool get _canAddMore => widget.debt.status != DebtStatus.cancelled;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode ?? (_canPay ? DebtSheetMode.payment : DebtSheetMode.addMore);
    if (_mode == DebtSheetMode.payment && !_canPay) {
      _mode = DebtSheetMode.addMore;
    }
    if (_mode == DebtSheetMode.payment && widget.debt.remainingAmount.isPositive) {
      _amountCtrl.text = widget.debt.remainingAmount.amount.toStringAsFixed(2);
    }
    _dueDate = widget.debt.dueDate;
    _accountId = widget.debt.accountId;
    _addSplitLeg();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    _remAmountCtrl.dispose();
    _remNoteCtrl.dispose();
    for (final l in _splitLegs) {
      l.dispose();
    }
    super.dispose();
  }

  void _switchMode(DebtSheetMode next) {
    if (_mode == next) return;
    setState(() {
      _mode = next;
      _error = null;
      _splitMode = false;
      if (next == DebtSheetMode.payment && widget.debt.remainingAmount.isPositive) {
        _amountCtrl.text = widget.debt.remainingAmount.amount.toStringAsFixed(2);
      } else {
        _amountCtrl.clear();
      }
    });
  }

  void _addSplitLeg({String? accId}) {
    final leg = _SplitLeg(accountId: accId);
    leg.amountCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _splitLegs.add(leg);
  }

  Decimal get _splitTotal {
    var sum = Decimal.zero;
    for (final l in _splitLegs) {
      final v = Decimal.tryParse(l.amountCtrl.text.trim().replaceAll(',', ''));
      if (v != null && v > Decimal.zero) sum = (sum + v).round(scale: 4);
    }
    return sum;
  }

  Future<void> _submit(List<FinancialAccount> accounts) async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(debtsRepositoryProvider);

      if (_mode == DebtSheetMode.addMore) {
        final legs = <DebtAllocationInput>[];
        if (_splitMode) {
          for (final l in _splitLegs) {
            if (l.accountId == null) throw Exception('Select an account for every line.');
            final amt = Money.parse(l.amountCtrl.text, currencyCode: widget.debt.currencyCode);
            if (!amt.isPositive) throw Exception('All amounts must be positive.');
            legs.add(DebtAllocationInput(
              accountId: l.accountId!,
              amount: amt,
              note: _notesCtrl.text,
            ));
          }
        } else {
          if (_accountId == null) throw Exception('Select an account.');
          final amt = Money.parse(_amountCtrl.text, currencyCode: widget.debt.currencyCode);
          if (!amt.isPositive) throw Exception('Amount must be positive.');
          legs.add(DebtAllocationInput(
            accountId: _accountId!,
            amount: amt,
            note: _notesCtrl.text,
          ));
        }

        await repo.addToDebt(
          userId: user.id,
          debtId: widget.debt.id,
          allocations: legs,
          entryDate: _entryDate,
          notes: _notesCtrl.text,
        );
      } else {
        if (_splitMode) {
          final legs = <DebtAllocationInput>[];
          var total = Money.zero(currencyCode: widget.debt.currencyCode);
          for (final l in _splitLegs) {
            if (l.accountId == null) throw Exception('Select an account for every payment line.');
            final amt = Money.parse(l.amountCtrl.text, currencyCode: widget.debt.currencyCode);
            if (!amt.isPositive) throw Exception('All split amounts must be positive.');
            total = total + amt;
            legs.add(DebtAllocationInput(
              accountId: l.accountId!,
              amount: amt,
              note: _notesCtrl.text,
            ));
          }
          if (total > widget.debt.remainingAmount) {
            throw Exception(
              'Payment total (${total.format()}) exceeds remaining balance (${widget.debt.remainingAmount.format()}).',
            );
          }
          await repo.recordSplitPayment(
            userId: user.id,
            debtId: widget.debt.id,
            allocations: legs,
            paymentDate: _entryDate,
            notes: _notesCtrl.text,
          );
        } else {
          if (_accountId == null) throw Exception('Select an account.');
          final amount = Money.parse(_amountCtrl.text, currencyCode: widget.debt.currencyCode);
          if (amount > widget.debt.remainingAmount) {
            throw Exception(
              'Payment exceeds remaining balance (${widget.debt.remainingAmount.format()}).',
            );
          }
          await repo.recordPayment(
            userId: user.id,
            debtId: widget.debt.id,
            accountId: _accountId!,
            amount: amount,
            paymentDate: _entryDate,
            notes: _notesCtrl.text,
          );
        }
      }

      invalidateFinancialProviders(ref);
      ref.invalidate(_debtPaymentsProvider((id: widget.debt.id, currency: widget.debt.currencyCode)));
      ref.invalidate(_debtAllocationsProvider(widget.debt.id));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final debt = widget.debt;
    final accounts = (ref.watch(activeAccountsProvider).asData?.value ?? [])
        .where((a) => a.currencyCode == debt.currencyCode)
        .toList();
    if (_accountId == null && accounts.isNotEmpty) {
      _accountId = accounts.first.id;
    }
    for (final l in _splitLegs) {
      if (l.accountId == null && accounts.isNotEmpty) l.accountId = accounts.first.id;
    }

    final paymentsAsync =
        ref.watch(_debtPaymentsProvider((id: debt.id, currency: debt.currencyCode)));
    final allocationsAsync = ref.watch(_debtAllocationsProvider(debt.id));
    final remindersAsync = ref.watch(debtRemindersByDebtProvider(debt.id));
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isAddMore = _mode == DebtSheetMode.addMore;
    final isSchedule = _mode == DebtSheetMode.schedule;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    debt.counterpartyName,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${l10n.t('remaining_balance')}: ${debt.remainingAmount.format()} / ${debt.originalAmount.format()}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),

            // Mode switcher: Record Payment vs Add More vs Repayment Schedule & Reminders
            if (_canAddMore) ...[
              const SizedBox(height: 14),
              SegmentedButton<DebtSheetMode>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6, vertical: 6)),
                ),
                segments: [
                  ButtonSegment(
                    value: DebtSheetMode.payment,
                    enabled: _canPay,
                    icon: const Icon(Icons.payments_outlined, size: 16),
                    label: Text(l10n.t('record_payment'), maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: DebtSheetMode.addMore,
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                    label: Text(l10n.t('add_to_debt_short'), maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: DebtSheetMode.schedule,
                    icon: const Icon(Icons.alarm_add_rounded, size: 16),
                    label: Text(
                      l10n.isArabic ? 'المواعيد' : 'Schedule',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => _switchMode(s.first),
              ),
              if (isAddMore) ...[
                const SizedBox(height: 8),
                Text(
                  debt.direction == DebtDirection.iOwe
                      ? l10n.t('add_to_debt_borrowed_hint')
                      : l10n.t('add_to_debt_lent_hint'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ],

            // Schedule & Installment Reminders Mode
            if (isSchedule) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.event_available_outlined, color: AppColors.primary),
                  title: Text(
                    l10n.isArabic ? 'تاريخ الاستحقاق النهائي للدين' : 'Overall Debt Due Date',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    _dueDate != null
                        ? DateFormat.yMMMd(l10n.locale.languageCode).format(_dueDate!)
                        : (l10n.isArabic ? 'غير محدد' : 'Not set'),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_dueDate != null)
                        IconButton(
                          tooltip: l10n.t('delete'),
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () async {
                            await ref.read(debtsRepositoryProvider).updateDebtDueDate(
                                  debtId: debt.id,
                                  dueDate: null,
                                );
                            setState(() => _dueDate = null);
                            invalidateFinancialProviders(ref);
                            await refreshUserNotifications(ref);
                          },
                        ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dueDate ?? DateTime.now().add(const Duration(days: 30)),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            await ref.read(debtsRepositoryProvider).updateDebtDueDate(
                                  debtId: debt.id,
                                  dueDate: picked,
                                );
                            setState(() => _dueDate = picked);
                            invalidateFinancialProviders(ref);
                            await refreshUserNotifications(ref);
                          }
                        },
                        child: Text(l10n.isArabic ? 'تحديد' : 'Set'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.isArabic
                    ? 'إضافة موعد سداد قسط وتذكير باليوم والساعة'
                    : 'Schedule Repayment Installment Reminder',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _remAmountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: l10n.isArabic
                      ? 'المبلغ المخطط سداده (${debt.currencyCode})'
                      : 'Planned Amount (${debt.currencyCode})',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _remDate,
                          firstDate: DateTime.now(),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _remDate = picked);
                      },
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(_remDate)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _remTime,
                        );
                        if (picked != null) setState(() => _remTime = picked);
                      },
                      icon: const Icon(Icons.access_time_rounded, size: 16),
                      label: Text(_remTime.format(context)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _remNoteCtrl,
                decoration: InputDecoration(
                  labelText: l10n.isArabic
                      ? 'ملاحظة (مثلاً: القسط الأول بعد المرتب)'
                      : 'Note (e.g. First installment after salary)',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _savingReminder
                    ? null
                    : () async {
                        final user = ref.read(currentUserProvider);
                        if (user == null || _remAmountCtrl.text.trim().isEmpty) return;
                        Money amt;
                        try {
                          amt = Money.parse(_remAmountCtrl.text, currencyCode: debt.currencyCode);
                          if (!amt.isPositive) return;
                        } catch (_) {
                          return;
                        }
                        setState(() => _savingReminder = true);
                        try {
                          final remindAt = DateTime(
                            _remDate.year,
                            _remDate.month,
                            _remDate.day,
                            _remTime.hour,
                            _remTime.minute,
                          );
                          await ref.read(debtsRepositoryProvider).createDebtReminder(
                                userId: user.id,
                                debtId: debt.id,
                                plannedAmount: amt,
                                remindAt: remindAt,
                                note: _remNoteCtrl.text,
                              );
                          _remAmountCtrl.clear();
                          _remNoteCtrl.clear();
                          ref.invalidate(debtRemindersByDebtProvider(debt.id));
                          ref.invalidate(allDebtRemindersProvider);
                          await refreshUserNotifications(ref);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.isArabic
                                      ? 'تم جدولة التذكير بنجاح! سيصلك إشعار في الموعد المحدد.'
                                      : 'Repayment reminder scheduled successfully!',
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) setState(() => _error = e.toString());
                        } finally {
                          if (mounted) setState(() => _savingReminder = false);
                        }
                      },
                icon: const Icon(Icons.alarm_add_rounded, size: 18),
                label: Text(l10n.isArabic ? 'حفظ موعد التذكير' : 'Save Reminder'),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.isArabic ? 'المواعيد المجدولة لهذا الدين' : 'Scheduled Reminders',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              remindersAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(e.toString()),
                data: (rems) {
                  if (rems.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l10n.isArabic
                            ? 'لا توجد مواعيد سداد مجدولة لهذا الدين بعد.'
                            : 'No repayment reminders scheduled yet.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    );
                  }
                  return Column(
                    children: rems.map((r) {
                      final dt = DateFormat.yMMMd(l10n.locale.languageCode)
                          .add_jm()
                          .format(r.remindAt.toLocal());
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Checkbox(
                          value: r.isCompleted,
                          onChanged: (v) async {
                            await ref
                                .read(debtsRepositoryProvider)
                                .toggleDebtReminderCompleted(r.id, v ?? false);
                            ref.invalidate(debtRemindersByDebtProvider(debt.id));
                            ref.invalidate(allDebtRemindersProvider);
                            await refreshUserNotifications(ref);
                          },
                        ),
                        title: Text(
                          r.plannedAmount.format(),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            decoration: r.isCompleted ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        subtitle: Text(
                          r.note != null && r.note!.isNotEmpty ? '$dt • ${r.note}' : dt,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.expense),
                          onPressed: () async {
                            await ref.read(debtsRepositoryProvider).deleteDebtReminder(r.id);
                            ref.invalidate(debtRemindersByDebtProvider(debt.id));
                            ref.invalidate(allDebtRemindersProvider);
                            await refreshUserNotifications(ref);
                          },
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
            ],

            if (!isSchedule && ((_canPay && !isAddMore) || (_canAddMore && isAddMore))) ...[
              const SizedBox(height: 10),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        isAddMore
                            ? l10n.t('split_across_accounts')
                            : l10n.t('split_repayment_mode'),
                      ),
                      value: _splitMode,
                      onChanged: (v) => setState(() {
                        _splitMode = v;
                        if (v && _splitLegs.length == 1 && accounts.length > 1) {
                          _addSplitLeg(accId: accounts[1].id);
                        }
                      }),
                    ),
                    if (!_splitMode) ...[
                      TextFormField(
                        controller: _amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: '${l10n.t('amount')} (${debt.currencyCode})',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return l10n.t('required_field');
                          try {
                            final m = Money.parse(v, currencyCode: debt.currencyCode);
                            if (!m.isPositive) return l10n.t('invalid_amount');
                            if (!isAddMore && m > debt.remainingAmount) {
                              return l10n.isArabic
                                  ? 'المبلغ يتجاوز المتبقي'
                                  : 'Exceeds remaining balance';
                            }
                            return null;
                          } catch (_) {
                            return l10n.t('invalid_amount');
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: accounts.any((a) => a.id == _accountId) ? _accountId : null,
                        decoration: InputDecoration(
                          labelText: isAddMore
                              ? (debt.direction == DebtDirection.iOwe
                                  ? l10n.t('destination_account')
                                  : l10n.t('source_account'))
                              : l10n.t('account'),
                        ),
                        items: accounts
                            .map((a) => DropdownMenuItem(
                                  value: a.id,
                                  child: Text('${a.name} (${a.balance.format()})'),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _accountId = v),
                        validator: (v) => v == null ? l10n.t('required_field') : null,
                      ),
                    ] else ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${l10n.isArabic ? 'الإجمالي' : 'Total'}: ${Money.fromDecimal(_splitTotal, currencyCode: debt.currencyCode).format()}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: (!isAddMore && _splitTotal > debt.remainingAmount.amount)
                                  ? AppColors.expense
                                  : AppColors.primary,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => setState(() => _addSplitLeg()),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(l10n.t('add_allocation')),
                          ),
                        ],
                      ),
                      for (int i = 0; i < _splitLegs.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  initialValue:
                                      accounts.any((a) => a.id == _splitLegs[i].accountId)
                                          ? _splitLegs[i].accountId
                                          : null,
                                  decoration: InputDecoration(
                                    labelText: '${l10n.t('account')} #${i + 1}',
                                    isDense: true,
                                  ),
                                  items: accounts
                                      .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                                      .toList(),
                                  onChanged: (v) => setState(() => _splitLegs[i].accountId = v),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _splitLegs[i].amountCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: l10n.t('amount'),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              if (_splitLegs.length > 1)
                                IconButton(
                                  onPressed: () {
                                    setState(() {
                                      final removed = _splitLegs.removeAt(i);
                                      removed.dispose();
                                    });
                                  },
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: AppColors.expense,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 8),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today_outlined, size: 18),
                      title: Text(l10n.t('date')),
                      subtitle: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(_entryDate)),
                      trailing: TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _entryDate,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setState(() {
                              _entryDate = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                _entryDate.hour,
                                _entryDate.minute,
                              );
                            });
                          }
                        },
                        child: Text(l10n.t('edit')),
                      ),
                    ),
                    TextFormField(
                      controller: _notesCtrl,
                      decoration: InputDecoration(labelText: l10n.t('notes')),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: AppColors.expense, fontSize: 13)),
                    ],
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _saving ? null : () => _submit(accounts),
                      icon: _saving
                          ? const SizedBox.shrink()
                          : Icon(
                              isAddMore ? Icons.add_rounded : Icons.check_rounded,
                              size: 20,
                            ),
                      label: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(isAddMore ? l10n.t('add_to_debt') : l10n.t('record_payment')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],

            // Receipts & Additional Borrowing/Lending Breakdown
            allocationsAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (allocs) {
                final receipts = allocs.where((a) => a.allocationType == 'receipt').toList();
                if (receipts.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('additions_history'),
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          ...receipts.map((r) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        [
                                          if (r.accountName != null) r.accountName!,
                                          if (r.referenceNote != null &&
                                              r.referenceNote!.trim().isNotEmpty)
                                            r.referenceNote!,
                                          DateFormat.MMMd(l10n.locale.languageCode)
                                              .format(r.createdAt.toLocal()),
                                        ].join(' • '),
                                        style: Theme.of(context).textTheme.bodySmall,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    AmountText(
                                      money: r.amount,
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              )),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),

            Text(
              l10n.t('payment_history'),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            paymentsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(e.toString()),
              data: (payments) {
                if (payments.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(l10n.t('no_payments_yet')),
                  );
                }
                return Column(
                  children: payments
                      .map((p) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.check_circle_outline, color: AppColors.income),
                            title: AmountText(money: p.amount),
                            subtitle: Text(
                              '${p.accountName ?? ''} • ${DateFormat.yMMMd(l10n.locale.languageCode).format(p.paymentDate.toLocal())}',
                            ),
                          ))
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
