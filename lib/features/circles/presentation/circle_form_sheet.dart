import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/circles_repository.dart';

class _PayoutDraft {
  _PayoutDraft({
    required this.monthCtrl,
    required this.amountCtrl,
    this.isReceived = false,
  });

  final TextEditingController monthCtrl;
  final TextEditingController amountCtrl;
  final bool isReceived;

  void dispose() {
    monthCtrl.dispose();
    amountCtrl.dispose();
  }
}

class CircleFormSheet extends ConsumerStatefulWidget {
  const CircleFormSheet({super.key, this.existing});
  final SavingsCircleSummary? existing;

  @override
  ConsumerState<CircleFormSheet> createState() => _CircleFormSheetState();
}

class _CircleFormSheetState extends ConsumerState<CircleFormSheet> {
  static const _colors = [
    '#0F766E',
    '#0284C7',
    '#2563EB',
    '#7C3AED',
    '#DB2777',
    '#DC2626',
    '#EA580C',
    '#D97706',
    '#16A34A',
    '#475569',
  ];

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _organizerCtrl = TextEditingController();
  final _monthlyCtrl = TextEditingController();
  final _monthsCtrl = TextEditingController(text: '10');
  final _notesCtrl = TextEditingController();

  late String _currency;
  late DateTime _startDate;
  late int _paymentDay;
  late int _reminderDaysBefore;
  late String _colorHex;
  final List<_PayoutDraft> _payouts = [];

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = e.name;
      _organizerCtrl.text = e.organizerName ?? '';
      _monthlyCtrl.text = e.monthlyAmount.amount.toString();
      _monthsCtrl.text = e.totalMonths.toString();
      _notesCtrl.text = e.notes ?? '';
      _currency = e.currencyCode;
      _startDate = e.startDate;
      _paymentDay = e.paymentDay;
      _reminderDaysBefore = e.reminderDaysBefore;
      _colorHex = _colors.contains(e.colorHex.toUpperCase()) ? e.colorHex : e.colorHex;
      for (final p in e.payouts) {
        _payouts.add(_PayoutDraft(
          monthCtrl: TextEditingController(text: p.monthNumber.toString()),
          amountCtrl: TextEditingController(text: p.expectedAmount.amount.toString()),
          isReceived: p.isReceived,
        ));
      }
    } else {
      _currency = ref.read(preferencesProvider).defaultCurrency;
      final now = DateTime.now();
      _startDate = DateTime(now.year, now.month, 1);
      _paymentDay = now.day.clamp(1, 28);
      _reminderDaysBefore = 2;
      _colorHex = _colors.first;
      _payouts.add(_PayoutDraft(
        monthCtrl: TextEditingController(text: '1'),
        amountCtrl: TextEditingController(),
      ));
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _organizerCtrl.dispose();
    _monthlyCtrl.dispose();
    _monthsCtrl.dispose();
    _notesCtrl.dispose();
    for (final p in _payouts) {
      p.dispose();
    }
    super.dispose();
  }

  Decimal get _totalCommitment {
    final m = Decimal.tryParse(_monthlyCtrl.text.trim()) ?? Decimal.zero;
    final n = int.tryParse(_monthsCtrl.text.trim()) ?? 0;
    if (m <= Decimal.zero || n <= 0) return Decimal.zero;
    return m * Decimal.fromInt(n);
  }

  Decimal get _totalExpectedPayouts {
    var sum = Decimal.zero;
    for (final p in _payouts) {
      final v = Decimal.tryParse(p.amountCtrl.text.trim()) ?? Decimal.zero;
      if (v > Decimal.zero) sum += v;
    }
    return sum;
  }

  void _addPayoutRow() {
    final months = int.tryParse(_monthsCtrl.text.trim()) ?? 10;
    final usedMonths = _payouts.map((p) => int.tryParse(p.monthCtrl.text.trim()) ?? 0).toSet();
    int suggested = 1;
    for (int i = 1; i <= months; i++) {
      if (!usedMonths.contains(i)) {
        suggested = i;
        break;
      }
    }
    final remaining = _totalCommitment - _totalExpectedPayouts;
    setState(() {
      _payouts.add(_PayoutDraft(
        monthCtrl: TextEditingController(text: suggested.toString()),
        amountCtrl: TextEditingController(
          text: remaining > Decimal.zero ? remaining.toString() : '',
        ),
      ));
    });
  }

  void _autoFillSinglePayout() {
    final total = _totalCommitment;
    if (total <= Decimal.zero || _payouts.isEmpty) return;
    if (_payouts.length == 1 && !_payouts.first.isReceived) {
      _payouts.first.amountCtrl.text = total.toString();
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);
    final months = int.tryParse(_monthsCtrl.text.trim()) ?? 0;
    final monthly = Decimal.tryParse(_monthlyCtrl.text.trim());
    if (monthly == null || monthly <= Decimal.zero) {
      setState(() => _error = l10n.t('invalid_amount'));
      return;
    }
    if (months < 2 || months > 120) {
      setState(() => _error = l10n.isArabic
          ? 'عدد الشهور يجب أن يكون بين 2 و 120 شهراً'
          : 'Total months must be between 2 and 120');
      return;
    }

    final payoutInputs = <CirclePayoutInput>[];
    for (final row in _payouts) {
      final mNum = int.tryParse(row.monthCtrl.text.trim()) ?? 0;
      final amt = Decimal.tryParse(row.amountCtrl.text.trim());
      if (mNum < 1 || mNum > months) {
        setState(() => _error = l10n.isArabic
            ? 'رقم شهر القبض يجب أن يكون بين 1 و $months'
            : 'Payout month must be between 1 and $months');
        return;
      }
      if (amt == null || amt <= Decimal.zero) {
        setState(() => _error = l10n.isArabic
            ? 'أدخل مبلغ قبض صحيح لكل دور'
            : 'Enter a valid positive amount for each payout turn');
        return;
      }
      payoutInputs.add(CirclePayoutInput(
        monthNumber: mNum,
        expectedAmount: Money.fromDecimal(amt, currencyCode: _currency),
        isReceived: row.isReceived,
      ));
    }

    if (payoutInputs.isEmpty) {
      setState(() => _error = l10n.isArabic
          ? 'أضف دور قبض واحد على الأقل'
          : 'Add at least one payout turn');
      return;
    }

    final totalCommit = monthly * Decimal.fromInt(months);
    final totalPayoutSum = payoutInputs.fold(
      Decimal.zero,
      (acc, p) => acc + p.expectedAmount.amount,
    );
    if (totalPayoutSum > totalCommit) {
      final excess = totalPayoutSum - totalCommit;
      setState(() => _error = l10n.isArabic
          ? 'مجموع مبالغ القبض (${Money.fromDecimal(totalPayoutSum, currencyCode: _currency).format(locale: 'ar')}) يتجاوز إجمالي أقساط الجمعية (${Money.fromDecimal(totalCommit, currencyCode: _currency).format(locale: 'ar')}) بمقدار ${Money.fromDecimal(excess, currencyCode: _currency).format(locale: 'ar')} — لا يمكن حفظ الجمعية.'
          : 'Total payouts (${Money.fromDecimal(totalPayoutSum, currencyCode: _currency).format()}) exceed total installments (${Money.fromDecimal(totalCommit, currencyCode: _currency).format()}) by ${Money.fromDecimal(excess, currencyCode: _currency).format()}.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(circlesRepositoryProvider);
      final monthlyMoney = Money.fromDecimal(monthly, currencyCode: _currency);
      if (widget.existing == null) {
        await repo.createCircle(
          name: _nameCtrl.text,
          monthlyAmount: monthlyMoney,
          totalMonths: months,
          startDate: _startDate,
          paymentDay: _paymentDay,
          reminderDaysBefore: _reminderDaysBefore,
          payouts: payoutInputs,
          organizerName: _organizerCtrl.text,
          colorHex: _colorHex,
          notes: _notesCtrl.text,
        );
      } else {
        await repo.updateCircle(
          circleId: widget.existing!.id,
          name: _nameCtrl.text,
          monthlyAmount: monthlyMoney,
          totalMonths: months,
          startDate: _startDate,
          paymentDay: _paymentDay,
          reminderDaysBefore: _reminderDaysBefore,
          organizerName: _organizerCtrl.text,
          colorHex: _colorHex,
          notes: _notesCtrl.text,
          payouts: payoutInputs,
        );
      }
      invalidateFinancialProviders(ref);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isEdit = widget.existing != null;
    final totalCommit = _totalCommitment;
    final totalPayout = _totalExpectedPayouts;
    final payoutMatches = totalCommit > Decimal.zero && totalCommit == totalPayout;
    final payoutExceeds = totalCommit > Decimal.zero && totalPayout > totalCommit;
    final payoutExcess = payoutExceeds ? (totalPayout - totalCommit) : Decimal.zero;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEdit ? l10n.t('edit_circle') : l10n.t('create_circle'),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                l10n.isArabic
                    ? 'أقساط الجمعية لا تُحسب كمصاريف، وقبض الدور لا يُحسب كدخل — يتم تتبع صافي موقفك تلقائياً ضمن "لك / عليك".'
                    : 'Installments are never counted as expenses and payouts are never income — your net position updates automatically.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: l10n.t('circle_name'),
                  hintText: l10n.isArabic ? 'مثال: جمعية البيت أو جمعية الشغل' : 'e.g., Family Circle',
                  prefixIcon: const Icon(Icons.groups_outlined),
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? l10n.t('required_field') : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _organizerCtrl,
                decoration: InputDecoration(
                  labelText: l10n.t('circle_organizer'),
                  hintText: l10n.isArabic ? 'اختياري (مثال: أم أحمد)' : 'Optional organizer name',
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _monthlyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: l10n.t('monthly_installment'),
                        hintText: '2000',
                      ),
                      onChanged: (_) => setState(() => _autoFillSinglePayout()),
                      validator: (v) {
                        final d = Decimal.tryParse((v ?? '').trim());
                        return (d == null || d <= Decimal.zero) ? l10n.t('invalid_amount') : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _currency,
                      decoration: InputDecoration(labelText: l10n.t('currency')),
                      items: const ['EGP', 'USD', 'SAR', 'EUR', 'AED']
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: isEdit
                          ? null
                          : (v) {
                              if (v != null) setState(() => _currency = v);
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _monthsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: l10n.t('total_months'),
                        hintText: '10',
                      ),
                      onChanged: (_) => setState(() => _autoFillSinglePayout()),
                      validator: (v) {
                        final n = int.tryParse((v ?? '').trim());
                        if (n == null || n < 2 || n > 120) {
                          return l10n.isArabic ? '2 - 120' : '2 - 120';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _startDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2040),
                        );
                        if (picked != null) {
                          setState(() => _startDate = DateTime(picked.year, picked.month, 1));
                        }
                      },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: l10n.t('circle_start_month'),
                          suffixIcon: const Icon(Icons.calendar_month_outlined, size: 18),
                        ),
                        child: Text(
                          DateFormat.yMMM(l10n.locale.languageCode).format(_startDate),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Payment Day of Month + Reminder Days Before
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.22)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.notifications_active_outlined,
                            size: 18, color: AppColors.primary),
                        const SizedBox(width: 6),
                        Text(
                          l10n.t('payment_schedule_reminders'),
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _paymentDay,
                            decoration: InputDecoration(
                              labelText: l10n.t('payment_day_of_month'),
                              isDense: true,
                            ),
                            items: List.generate(
                              31,
                              (i) => DropdownMenuItem(
                                value: i + 1,
                                child: Text(l10n.isArabic ? 'يوم ${i + 1}' : 'Day ${i + 1}'),
                              ),
                            ),
                            onChanged: (v) {
                              if (v != null) setState(() => _paymentDay = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _reminderDaysBefore,
                            decoration: InputDecoration(
                              labelText: l10n.t('remind_before_days'),
                              isDense: true,
                            ),
                            items: [0, 1, 2, 3, 5, 7].map((d) {
                              final label = d == 0
                                  ? (l10n.isArabic ? 'في نفس اليوم' : 'Same day')
                                  : (l10n.isArabic ? 'قبل $d يوم' : '$d day(s) before');
                              return DropdownMenuItem(value: d, child: Text(label));
                            }).toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _reminderDaysBefore = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.isArabic
                          ? (_reminderDaysBefore == 0
                              ? 'سيصلك تنبيه في يوم $_paymentDay من كل شهر الساعة 9 صباحاً.'
                              : 'سيصلك تنبيه قبل يوم $_paymentDay بـ $_reminderDaysBefore يوم، وتنبيه آخر في نفس يوم السداد.')
                          : (_reminderDaysBefore == 0
                              ? 'You will be notified on day $_paymentDay of each month at 9:00 AM.'
                              : 'Reminder $_reminderDaysBefore day(s) before day $_paymentDay + on the due day.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Payout Turns Section (1 or multiple turns!)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.t('payout_turns'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  TextButton.icon(
                    onPressed: _addPayoutRow,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(l10n.t('add_payout_turn')),
                  ),
                ],
              ),
              ...List.generate(_payouts.length, (i) {
                final row = _payouts[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 96,
                        child: TextFormField(
                          controller: row.monthCtrl,
                          enabled: !row.isReceived,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: l10n.t('month_number'),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: row.amountCtrl,
                          enabled: !row.isReceived,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: l10n.t('expected_payout_amount'),
                            isDense: true,
                            suffixText: _currency,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (row.isReceived)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(Icons.check_circle, color: AppColors.income, size: 20),
                        )
                      else if (_payouts.length > 1)
                        IconButton(
                          onPressed: () {
                            setState(() {
                              final removed = _payouts.removeAt(i);
                              removed.dispose();
                            });
                          },
                          icon: const Icon(Icons.remove_circle_outline, color: AppColors.expense),
                        ),
                    ],
                  ),
                );
              }),

              if (totalCommit > Decimal.zero) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: (payoutExceeds
                            ? AppColors.expense
                            : (payoutMatches ? AppColors.income : AppColors.warning))
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (payoutExceeds
                              ? AppColors.expense
                              : (payoutMatches ? AppColors.income : AppColors.warning))
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l10n.isArabic
                                ? 'إجمالي الأقساط: ${Money.fromDecimal(totalCommit, currencyCode: _currency).format(locale: l10n.locale.languageCode)}'
                                : 'Total Installments: ${Money.fromDecimal(totalCommit, currencyCode: _currency).format(locale: l10n.locale.languageCode)}',
                            style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            l10n.isArabic
                                ? 'إجمالي القبض: ${Money.fromDecimal(totalPayout, currencyCode: _currency).format(locale: l10n.locale.languageCode)}'
                                : 'Total Payout: ${Money.fromDecimal(totalPayout, currencyCode: _currency).format(locale: l10n.locale.languageCode)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: payoutExceeds
                                  ? AppColors.expense
                                  : (payoutMatches ? AppColors.income : AppColors.warning),
                            ),
                          ),
                        ],
                      ),
                      if (payoutExceeds) ...[
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.warning_amber_rounded,
                                size: 17, color: AppColors.expense),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l10n.isArabic
                                    ? 'تنبيه: مجموع القبض أكبر من إجمالي الأقساط بـ ${Money.fromDecimal(payoutExcess, currencyCode: _currency).format(locale: 'ar')}! عدّل مبالغ القبض لتتمكن من الحفظ.'
                                    : 'Warning: Total payouts exceed installments by ${Money.fromDecimal(payoutExcess, currencyCode: _currency).format()}! Adjust payout amounts to save.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.expense,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 10-Color Calm Accent Palette
              Text(
                l10n.isArabic ? 'لون البطاقة' : 'Card Color',
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: _colors.map((hex) {
                  final color = AppColors.parseHex(hex);
                  final selected = _colorHex.toUpperCase() == hex.toUpperCase();
                  return GestureDetector(
                    onTap: () => setState(() => _colorHex = hex),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: theme.colorScheme.onSurface, width: 2.4)
                            : null,
                      ),
                      child: selected
                          ? const Icon(Icons.check, color: Colors.white, size: 16)
                          : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                decoration: InputDecoration(labelText: l10n.t('notes')),
                maxLines: 2,
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: (_saving || payoutExceeds) ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.t('save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
