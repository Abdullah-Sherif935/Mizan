import 'dart:ui' show PointerDeviceKind;
import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/domain/account_model.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../data/circles_repository.dart';
import 'circle_form_sheet.dart';

enum CircleSheetMode { pay, payout, history }

class _PayoutAllocDraft {
  _PayoutAllocDraft({this.accountId, String initialAmount = ''})
      : amountCtrl = TextEditingController(text: initialAmount);

  String? accountId;
  final TextEditingController amountCtrl;

  void dispose() => amountCtrl.dispose();
}

class CircleDetailSheet extends ConsumerStatefulWidget {
  const CircleDetailSheet({
    super.key,
    required this.circle,
    this.initialMode = CircleSheetMode.pay,
  });

  final SavingsCircleSummary circle;
  final CircleSheetMode initialMode;

  @override
  ConsumerState<CircleDetailSheet> createState() => _CircleDetailSheetState();
}

class _CircleDetailSheetState extends ConsumerState<CircleDetailSheet> {
  final _timelineScrollCtrl = ScrollController();
  late CircleSheetMode _mode;
  late int _selectedMonth;
  String? _payAccountId;
  late final TextEditingController _payAmountCtrl;
  final _payNotesCtrl = TextEditingController();
  late DateTime _payDate;

  String? _selectedPayoutId;
  final List<_PayoutAllocDraft> _payoutAllocs = [];
  final _payoutNotesCtrl = TextEditingController();
  late DateTime _payoutDate;

  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _selectedMonth = widget.circle.nextUnpaidMonth;
    _payDate = widget.circle.dueDateForMonth(_selectedMonth);
    _payAmountCtrl = TextEditingController(text: widget.circle.monthlyAmount.amount.toString());
    final pending = widget.circle.pendingPayouts;
    if (pending.isNotEmpty) {
      _selectedPayoutId = pending.first.id;
      _payoutDate = widget.circle.dueDateForMonth(pending.first.monthNumber);
      _payoutAllocs.add(
        _PayoutAllocDraft(initialAmount: pending.first.expectedAmount.amount.toString()),
      );
    } else {
      _payoutDate = DateTime.now();
      _payoutAllocs.add(_PayoutAllocDraft());
    }
  }

  @override
  void dispose() {
    _timelineScrollCtrl.dispose();
    _payAmountCtrl.dispose();
    _payNotesCtrl.dispose();
    _payoutNotesCtrl.dispose();
    for (final a in _payoutAllocs) {
      a.dispose();
    }
    super.dispose();
  }

  void _scrollTimelineBy(double delta) {
    if (!_timelineScrollCtrl.hasClients) return;
    final pos = _timelineScrollCtrl.position;
    final target = (_timelineScrollCtrl.offset + delta).clamp(0.0, pos.maxScrollExtent);
    _timelineScrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  SavingsCircleSummary _liveCircle() {
    final list = ref.watch(circlesListProvider).asData?.value ?? const [];
    for (final c in list) {
      if (c.id == widget.circle.id) return c;
    }
    return widget.circle;
  }

  Future<void> _reverseCircleEntry({
    required String entryId,
    required String title,
    required String message,
    TransactionRecord? original,
  }) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showMizanConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: l10n.t('delete'),
      isDestructive: true,
    );
    if (!confirmed) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(transactionsRepositoryProvider).reverseEntry(
            entryId: entryId,
            reason: 'Cancelled from savings circle history',
            original: original,
          );
      invalidateFinancialProviders(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.isArabic
                  ? 'تم إلغاء القيد وتحديث رصيد الحساب والجمعية بنجاح'
                  : 'Entry reversed and balances updated',
            ),
          ),
        );
      }
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitPayment(SavingsCircleSummary circle) async {
    final l10n = AppLocalizations.of(context);
    final amt = Decimal.tryParse(_payAmountCtrl.text.trim());
    if (amt == null || amt <= Decimal.zero) {
      setState(() => _error = l10n.t('invalid_amount'));
      return;
    }
    if (_payAccountId == null) {
      setState(() => _error = l10n.isArabic ? 'اختر الحساب المالي' : 'Select a financial account');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(circlesRepositoryProvider).payContribution(
            circle: circle,
            accountId: _payAccountId!,
            amount: Money.fromDecimal(amt, currencyCode: circle.currencyCode),
            monthNumber: _selectedMonth,
            entryDate: _payDate,
            notes: _payNotesCtrl.text,
          );
      invalidateFinancialProviders(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.isArabic
                  ? 'تم تسجيل قسط شهر $_selectedMonth بنجاح'
                  : 'Month $_selectedMonth installment recorded',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitPayout(
    SavingsCircleSummary circle,
    CirclePayoutTurn payout,
  ) async {
    final l10n = AppLocalizations.of(context);
    final inputs = <CirclePayoutAllocation>[];
    for (final row in _payoutAllocs) {
      final d = Decimal.tryParse(row.amountCtrl.text.trim());
      if (row.accountId == null || d == null || d <= Decimal.zero) {
        setState(() => _error = l10n.isArabic
            ? 'اختر الحساب وأدخل مبلغاً صحيحاً في كل سطر'
            : 'Select an account and enter a valid positive amount for each row');
        return;
      }
      inputs.add(CirclePayoutAllocation(
        accountId: row.accountId!,
        amount: Money.fromDecimal(d, currencyCode: circle.currencyCode),
      ));
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(circlesRepositoryProvider).receivePayout(
            circle: circle,
            payout: payout,
            allocations: inputs,
            entryDate: _payoutDate,
            notes: _payoutNotesCtrl.text,
          );
      invalidateFinancialProviders(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.isArabic
                  ? 'تم تسجيل قبض دور شهر ${payout.monthNumber} وإضافته لحسابك'
                  : 'Month ${payout.monthNumber} payout credited to your account',
            ),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final circle = _liveCircle();
    final accent = AppColors.parseHex(circle.colorHex);
    final accounts = (ref.watch(activeAccountsProvider).asData?.value ?? const <FinancialAccount>[])
        .where((a) => a.currencyCode == circle.currencyCode)
        .toList();

    if (_payAccountId == null && accounts.isNotEmpty) {
      _payAccountId = accounts.first.id;
    }
    for (final a in _payoutAllocs) {
      if (a.accountId == null && accounts.isNotEmpty) {
        a.accountId = accounts.first.id;
      }
    }

    final pendingPayouts = circle.pendingPayouts;
    CirclePayoutTurn? activePayout;
    if (pendingPayouts.isNotEmpty) {
      activePayout = pendingPayouts.firstWhere(
        (p) => p.id == _selectedPayoutId,
        orElse: () => pendingPayouts.first,
      );
      _selectedPayoutId = activePayout.id;
    }

    final net = circle.netPosition;
    final Color posColor;
    final String posTitle;
    final String posHint;
    if (net.isPositive) {
      posColor = AppColors.debtOwedToMe;
      posTitle = l10n.isArabic ? 'لك عند الجمعية' : 'Owed to You';
      posHint = l10n.isArabic
          ? 'مُضاف تلقائياً ضمن "أموال لي عند الآخرين"'
          : 'Counted in Money Owed to Me';
    } else if (net.isNegative) {
      posColor = AppColors.debtIOwe;
      posTitle = l10n.isArabic ? 'عليك للجمعية' : 'You Owe Circle';
      posHint = l10n.isArabic
          ? 'مُضاف تلقائياً ضمن "ديون عليّ"'
          : 'Counted in Money I Owe';
    } else {
      posColor = AppColors.income;
      posTitle = l10n.isArabic ? 'الحساب متوازن' : 'Settled / Balanced';
      posHint = l10n.isArabic ? 'المدفوع يساوي المقبوض تماماً' : 'Paid equals received';
    }

    final paidMonths = circle.paidMonths;
    final payoutByMonth = {for (final p in circle.payouts) p.monthNumber: p};

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.groups_rounded, color: accent, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        circle.name,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        [
                          if (circle.organizerName != null && circle.organizerName!.isNotEmpty)
                            circle.organizerName!,
                          l10n.isArabic
                              ? 'يوم ${circle.paymentDay} شهرياً'
                              : 'Day ${circle.paymentDay} monthly',
                        ].join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.t('edit'),
                  onPressed: () async {
                    await showModalBottomSheet<bool>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => CircleFormSheet(existing: circle),
                    );
                  },
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Calm Net Position Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: posColor.withValues(alpha: isDark ? 0.16 : 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: posColor.withValues(alpha: 0.32)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            posTitle,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: posColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            posHint,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      AmountText(
                        money: net.abs(),
                        color: posColor,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Divider(height: 1, color: posColor.withValues(alpha: 0.2)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _MiniStat(
                          label: l10n.t('circle_total_paid'),
                          child: AmountText(
                            money: circle.totalPaid,
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _MiniStat(
                          label: l10n.t('circle_total_received'),
                          child: AmountText(
                            money: circle.totalReceived,
                            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _MiniStat(
                          label: l10n.isArabic ? 'المتبقي' : 'Remaining',
                          child: Text(
                            circle.remainingMonths == 0
                                ? (l10n.isArabic ? 'اكتملت ✓' : 'Done ✓')
                                : (l10n.isArabic
                                    ? '${circle.remainingMonths} / ${circle.totalMonths} شهور'
                                    : '${circle.remainingMonths} / ${circle.totalMonths} mo'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: circle.remainingMonths == 0 ? AppColors.income : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Visual Monthly Timeline (Month 1 .. N) with interactive horizontal scrollbar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.t('circle_timeline'),
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      padding: EdgeInsets.zero,
                      tooltip: l10n.isArabic ? 'السابق' : 'Previous',
                      onPressed: () => _scrollTimelineBy(-180),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                      padding: EdgeInsets.zero,
                      tooltip: l10n.isArabic ? 'التالي' : 'Next',
                      onPressed: () => _scrollTimelineBy(180),
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 84,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: Scrollbar(
                  controller: _timelineScrollCtrl,
                  thumbVisibility: true,
                  interactive: true,
                  thickness: 6,
                  radius: const Radius.circular(8),
                  child: ListView.separated(
                    controller: _timelineScrollCtrl,
                    padding: const EdgeInsets.only(bottom: 14),
                    scrollDirection: Axis.horizontal,
                    itemCount: circle.totalMonths,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final mNum = idx + 1;
                      final isPaid = paidMonths.contains(mNum);
                      final payout = payoutByMonth[mNum];
                      final due = circle.dueDateForMonth(mNum);
                      final isSelected = (_mode == CircleSheetMode.pay && _selectedMonth == mNum) ||
                          (_mode == CircleSheetMode.payout &&
                              payout != null &&
                              payout.id == activePayout?.id);

                      final Color chipBg;
                      final Color chipBorder;
                      if (payout != null) {
                        chipBg = (payout.isReceived ? AppColors.income : AppColors.warning)
                            .withValues(alpha: isDark ? 0.22 : 0.14);
                        chipBorder = payout.isReceived ? AppColors.income : AppColors.warning;
                      } else if (isPaid) {
                        chipBg = AppColors.income.withValues(alpha: isDark ? 0.16 : 0.10);
                        chipBorder = AppColors.income.withValues(alpha: 0.55);
                      } else {
                        chipBg = theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45);
                        chipBorder = isSelected ? accent : theme.dividerColor.withValues(alpha: 0.4);
                      }

                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            final selectPayoutTurn = payout != null &&
                                !payout.isReceived &&
                                (_mode == CircleSheetMode.payout || isPaid);
                            if (selectPayoutTurn) {
                              _selectedPayoutId = payout.id;
                              _payoutDate = circle.dueDateForMonth(payout.monthNumber);
                              _payoutAllocs
                                ..forEach((a) => a.dispose())
                                ..clear()
                                ..add(_PayoutAllocDraft(
                                  accountId: accounts.isNotEmpty ? accounts.first.id : null,
                                  initialAmount: payout.expectedAmount.amount.toString(),
                                ));
                              _mode = CircleSheetMode.payout;
                            } else {
                              _selectedMonth = mNum;
                              _payDate = circle.dueDateForMonth(mNum);
                              _mode = CircleSheetMode.pay;
                            }
                          });
                        },
                        child: Container(
                          width: 74,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                          decoration: BoxDecoration(
                            color: chipBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? accent : chipBorder,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    l10n.isArabic ? 'ش$mNum' : 'M$mNum',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (isPaid) ...[
                                    const SizedBox(width: 3),
                                    const Icon(Icons.check_circle,
                                        size: 13, color: AppColors.income),
                                  ],
                                  if (payout != null) ...[
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.monetization_on_rounded,
                                      size: 13,
                                      color:
                                          payout.isReceived ? AppColors.income : AppColors.warning,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                DateFormat('d MMM', l10n.locale.languageCode).format(due),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Mode Switcher: Pay Installment | Receive Payout | History
            SegmentedButton<CircleSheetMode>(
              segments: [
                ButtonSegment(
                  value: CircleSheetMode.pay,
                  icon: const Icon(Icons.payments_outlined, size: 17),
                  label: Text(l10n.t('pay_installment')),
                ),
                ButtonSegment(
                  value: CircleSheetMode.payout,
                  icon: const Icon(Icons.account_balance_wallet_outlined, size: 17),
                  label: Text(l10n.t('receive_payout')),
                ),
                ButtonSegment(
                  value: CircleSheetMode.history,
                  icon: const Icon(Icons.history_rounded, size: 17),
                  label: Text(l10n.t('circle_history')),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() {
                _mode = s.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 16),

            if (_mode == CircleSheetMode.pay) ...[
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('pay_month_$_selectedMonth'),
                      initialValue: _selectedMonth.clamp(1, circle.totalMonths),
                      decoration: InputDecoration(labelText: l10n.t('month_number')),
                      items: List.generate(circle.totalMonths, (i) {
                        final m = i + 1;
                        final done = paidMonths.contains(m);
                        return DropdownMenuItem(
                          value: m,
                          child: Text(
                            l10n.isArabic
                                ? 'شهر $m${done ? " (مدفوع ✓)" : ""}'
                                : 'Month $m${done ? " (Paid ✓)" : ""}',
                          ),
                        );
                      }),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _selectedMonth = v;
                            _payDate = circle.dueDateForMonth(v);
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _payAmountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: '${l10n.t('amount')} (${circle.currencyCode})',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: accounts.any((a) => a.id == _payAccountId) ? _payAccountId : null,
                decoration: InputDecoration(labelText: l10n.t('source_account')),
                items: accounts
                    .map((a) => DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} (${a.balance.format()})'),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _payAccountId = v),
              ),
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _payDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2040),
                  );
                  if (picked != null) setState(() => _payDate = picked);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: l10n.t('date'),
                    suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  child: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(_payDate)),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _payNotesCtrl,
                decoration: InputDecoration(labelText: l10n.t('notes')),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _submitting ? null : () => _submitPayment(circle),
                icon: const Icon(Icons.check_circle_outline),
                label: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.t('pay_installment')),
              ),
            ] else if (_mode == CircleSheetMode.payout) ...[
              if (activePayout == null)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.income.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: AppColors.income),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.isArabic
                              ? 'تم قبض جميع أدوار هذه الجمعية بالكامل!'
                              : 'All payout turns for this circle have been received!',
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('payout_turn_${activePayout.id}'),
                  initialValue: activePayout.id,
                  decoration: InputDecoration(labelText: l10n.t('select_payout_turn')),
                  items: pendingPayouts
                      .map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              l10n.isArabic
                                  ? 'دور شهر ${p.monthNumber} — ${p.expectedAmount.format(locale: 'ar')}'
                                  : 'Month ${p.monthNumber} — ${p.expectedAmount.format()}',
                            ),
                          ))
                      .toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final chosen = pendingPayouts.firstWhere((p) => p.id == id);
                    setState(() {
                      _selectedPayoutId = id;
                      _payoutDate = circle.dueDateForMonth(chosen.monthNumber);
                      if (_payoutAllocs.length == 1) {
                        _payoutAllocs.first.amountCtrl.text =
                            chosen.expectedAmount.amount.toString();
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      l10n.isArabic ? 'حسابات الاستلام' : 'Destination Account(s)',
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _payoutAllocs.add(_PayoutAllocDraft(
                            accountId: accounts.isNotEmpty ? accounts.first.id : null,
                          ));
                        });
                      },
                      icon: const Icon(Icons.call_split_rounded, size: 17),
                      label: Text(l10n.isArabic ? 'توزيع على حساب آخر' : 'Split Account'),
                    ),
                  ],
                ),
                ...List.generate(_payoutAllocs.length, (i) {
                  final row = _payoutAllocs[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue:
                                accounts.any((a) => a.id == row.accountId) ? row.accountId : null,
                            decoration: InputDecoration(
                              labelText: l10n.t('destination_account'),
                              isDense: true,
                            ),
                            items: accounts
                                .map((a) => DropdownMenuItem(
                                      value: a.id,
                                      child: Text(a.name, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() => row.accountId = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: row.amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: l10n.t('amount'),
                              isDense: true,
                            ),
                          ),
                        ),
                        if (_payoutAllocs.length > 1)
                          IconButton(
                            onPressed: () {
                              setState(() {
                                final removed = _payoutAllocs.removeAt(i);
                                removed.dispose();
                              });
                            },
                            icon: const Icon(Icons.remove_circle_outline, color: AppColors.expense),
                          ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _payoutDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2040),
                    );
                    if (picked != null) setState(() => _payoutDate = picked);
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: l10n.t('date'),
                      suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    child: Text(DateFormat.yMMMd(l10n.locale.languageCode).format(_payoutDate)),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _payoutNotesCtrl,
                  decoration: InputDecoration(labelText: l10n.t('notes')),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _submitting ? null : () => _submitPayout(circle, activePayout!),
                  icon: const Icon(Icons.south_west_rounded),
                  label: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.t('confirm_receive_payout')),
                ),
              ],
            ] else ...[
              // History Tab
              if (circle.payouts.isNotEmpty) ...[
                Text(
                  l10n.t('payout_turns'),
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                ...circle.payouts.map((p) => Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          p.isReceived ? Icons.check_circle : Icons.schedule_rounded,
                          color: p.isReceived ? AppColors.income : AppColors.warning,
                        ),
                        title: Text(
                          l10n.isArabic ? 'دور شهر ${p.monthNumber}' : 'Month ${p.monthNumber} Turn',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          p.isReceived && p.receivedAt != null
                              ? '${l10n.isArabic ? "تم القبض في" : "Received"} ${DateFormat.yMMMd(l10n.locale.languageCode).format(p.receivedAt!.toLocal())}'
                              : '${l10n.isArabic ? "الموعد المتوقع:" : "Expected:"} ${DateFormat.yMMMd(l10n.locale.languageCode).format(circle.dueDateForMonth(p.monthNumber))}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AmountText(
                              money: p.isReceived ? p.receivedAmount : p.expectedAmount,
                              color: p.isReceived ? AppColors.income : AppColors.warning,
                              style: theme.textTheme.titleSmall,
                            ),
                            if (p.isReceived && p.journalEntryId != null)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: l10n.t('delete'),
                                onPressed: _submitting
                                    ? null
                                    : () => _reverseCircleEntry(
                                          entryId: p.journalEntryId!,
                                          title: l10n.isArabic ? 'إلغاء قبض الدور' : 'Cancel Payout',
                                          message: l10n.isArabic
                                              ? 'هل تريد إلغاء قبض دور شهر ${p.monthNumber}؟ سيتم خصم المبلغ من الحساب وإعادة الدور كغير مقبوض.'
                                              : 'Cancel Month ${p.monthNumber} payout? The amount will be reversed from your account.',
                                        ),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                  color: AppColors.expense,
                                ),
                              ),
                          ],
                        ),
                      ),
                    )),
                const SizedBox(height: 10),
              ],
              Text(
                l10n.isArabic ? 'الأقساط المدفوعة' : 'Paid Installments',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              if (circle.contributions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    l10n.isArabic ? 'لم يتم دفع أي قسط بعد.' : 'No installments paid yet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ...circle.contributions.map((c) => Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.payments_outlined, color: AppColors.primary),
                        title: Text(
                          l10n.isArabic ? 'قسط شهر ${c.monthNumber}' : 'Month ${c.monthNumber} Installment',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (c.accountName != null) c.accountName!,
                            DateFormat.yMMMd(l10n.locale.languageCode).format(c.paidAt.toLocal()),
                            if (c.notes != null && c.notes!.trim().isNotEmpty) c.notes!.trim(),
                          ].join(' • '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AmountText(
                              money: c.amount,
                              style: theme.textTheme.titleSmall,
                            ),
                            if (c.journalEntryId != null)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: l10n.t('delete'),
                                onPressed: _submitting
                                    ? null
                                    : () => _reverseCircleEntry(
                                          entryId: c.journalEntryId!,
                                          title: l10n.isArabic
                                              ? 'إلغاء القسط المدفوع'
                                              : 'Cancel Installment',
                                          message: l10n.isArabic
                                              ? 'هل تريد إلغاء قسط شهر ${c.monthNumber}؟ سيتم إرجاع المبلغ لحسابك وتحديث الجمعية.'
                                              : 'Cancel Month ${c.monthNumber} installment? The amount will be refunded to your account.',
                                          original: TransactionRecord(
                                            id: c.journalEntryId!,
                                            userId: '',
                                            entryType: JournalEntryType.circleContribution,
                                            status: JournalEntryStatus.posted,
                                            entryDate: c.paidAt,
                                            currencyCode: circle.currencyCode,
                                            amount: c.amount,
                                            feeAmount: Money.zero(currencyCode: circle.currencyCode),
                                            description: '${circle.name} — قسط شهر ${c.monthNumber}',
                                            accountId: c.accountId,
                                            accountName: c.accountName,
                                          ),
                                        ),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                  color: AppColors.expense,
                                ),
                              ),
                          ],
                        ),
                      ),
                    )),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 2),
        child,
      ],
    );
  }
}
