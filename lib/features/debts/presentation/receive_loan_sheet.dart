import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/domain/account_model.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/debts_repository.dart';

class _AllocationRowState {
  _AllocationRowState({this.accountId, String amount = '', String note = ''})
      : amountCtrl = TextEditingController(text: amount),
        noteCtrl = TextEditingController(text: note);

  String? accountId;
  final TextEditingController amountCtrl;
  final TextEditingController noteCtrl;

  void dispose() {
    amountCtrl.dispose();
    noteCtrl.dispose();
  }
}

/// Multi-account "Receive Loan" workflow creating ONE debt record and ONE atomic
/// double-entry journal entry across 1..N receiving financial accounts.
class ReceiveLoanSheet extends ConsumerStatefulWidget {
  const ReceiveLoanSheet({super.key});

  @override
  ConsumerState<ReceiveLoanSheet> createState() => _ReceiveLoanSheetState();
}

class _ReceiveLoanSheetState extends ConsumerState<ReceiveLoanSheet> {
  final _formKey = GlobalKey<FormState>();
  final _lenderCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();

  late String _currency;
  DateTime _loanDate = DateTime.now();
  DateTime? _dueDate;
  final List<_AllocationRowState> _rows = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currency = ref.read(preferencesProvider).defaultCurrency;
    _totalCtrl.addListener(_onAmountsChanged);
    _addRow();
  }

  void _onAmountsChanged() {
    if (mounted) setState(() {});
  }

  void _addRow({String? defaultAccountId}) {
    final row = _AllocationRowState(accountId: defaultAccountId);
    row.amountCtrl.addListener(_onAmountsChanged);
    _rows.add(row);
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) return;
    final removed = _rows.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  @override
  void dispose() {
    _lenderCtrl.dispose();
    _totalCtrl.dispose();
    _purposeCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Decimal? _tryParseDecimal(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    return Decimal.tryParse(cleaned);
  }

  Decimal get _parsedTotal => _tryParseDecimal(_totalCtrl.text) ?? Decimal.zero;

  Decimal get _allocatedSum {
    var sum = Decimal.zero;
    for (final r in _rows) {
      final v = _tryParseDecimal(r.amountCtrl.text);
      if (v != null && v > Decimal.zero) {
        sum = (sum + v).round(scale: 4);
      }
    }
    return sum;
  }

  Decimal get _remainingUnallocated => (_parsedTotal - _allocatedSum).round(scale: 4);

  bool _canSubmit(List<FinancialAccount> eligibleAccounts) {
    if (_saving || eligibleAccounts.isEmpty) return false;
    if (_parsedTotal <= Decimal.zero) return false;
    if (_rows.isEmpty) return false;
    if (_remainingUnallocated != Decimal.zero) return false;
    for (final r in _rows) {
      final v = _tryParseDecimal(r.amountCtrl.text);
      if (r.accountId == null || v == null || v <= Decimal.zero) return false;
      if (!eligibleAccounts.any((a) => a.id == r.accountId)) return false;
    }
    return true;
  }

  Future<void> _submit(List<FinancialAccount> eligibleAccounts) async {
    if (!_formKey.currentState!.validate()) return;
    if (!_canSubmit(eligibleAccounts)) {
      setState(() => _error = 'Allocated amounts must match the total loan amount exactly.');
      return;
    }

    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final totalMoney = Money.fromDecimal(_parsedTotal, currencyCode: _currency);
      final allocations = _rows
          .map(
            (r) => DebtAllocationInput(
              accountId: r.accountId!,
              amount: Money.fromDecimal(_tryParseDecimal(r.amountCtrl.text)!, currencyCode: _currency),
              note: r.noteCtrl.text,
            ),
          )
          .toList();

      await ref.read(debtsRepositoryProvider).createMultiAccountLoan(
            userId: user.id,
            lenderName: _lenderCtrl.text,
            totalAmount: totalMoney,
            allocations: allocations,
            loanDate: _loanDate,
            dueDate: _dueDate,
            description: _purposeCtrl.text,
          );

      invalidateFinancialProviders(ref);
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
    final theme = Theme.of(context);
    final allAccounts = ref.watch(activeAccountsProvider).asData?.value ?? [];
    final eligibleAccounts = allAccounts.where((a) => a.currencyCode == _currency).toList();

    // Auto-select default account for empty rows if available
    for (final r in _rows) {
      if (r.accountId != null && !eligibleAccounts.any((a) => a.id == r.accountId)) {
        r.accountId = null;
      }
      if (r.accountId == null && eligibleAccounts.isNotEmpty) {
        r.accountId = eligibleAccounts.first.id;
      }
    }

    final remaining = _remainingUnallocated;
    final isMatched = _parsedTotal > Decimal.zero && remaining == Decimal.zero;
    final isOver = remaining < Decimal.zero;

    final statusColor = isMatched
        ? AppColors.income
        : (isOver ? AppColors.expense : AppColors.warning);
    final statusBg = isMatched
        ? AppColors.incomeSoft
        : (isOver ? AppColors.expenseSoft : AppColors.warningSoft);

    final statusText = isMatched
        ? l10n.t('allocation_matched')
        : isOver
            ? '${l10n.t('over_allocated_by')}: ${Money.fromDecimal(remaining.abs(), currencyCode: _currency).format(locale: l10n.locale.languageCode)}'
            : '${l10n.t('remaining_unallocated')}: ${Money.fromDecimal(remaining, currencyCode: _currency).format(locale: l10n.locale.languageCode)}';

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, bottomInset + 22),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      l10n.t('receive_loan_multi'),
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _lenderCtrl,
                decoration: InputDecoration(
                  labelText: l10n.t('lender_name'),
                  prefixIcon: const Icon(Icons.person_outline),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? l10n.t('required_field') : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _totalCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: l10n.t('total_loan_amount'),
                        prefixIcon: const Icon(Icons.payments_outlined),
                      ),
                      validator: (v) {
                        final dec = _tryParseDecimal(v ?? '');
                        if (dec == null || dec <= Decimal.zero) {
                          return l10n.t('invalid_amount');
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _currency,
                      decoration: InputDecoration(labelText: l10n.t('currency')),
                      items: Money.supportedCurrencies
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _currency = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today_outlined, size: 18),
                      title: Text(l10n.t('loan_date'), style: theme.textTheme.bodySmall),
                      subtitle: Text(
                        DateFormat.yMMMd(l10n.locale.languageCode).format(_loanDate),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _loanDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _loanDate = d);
                      },
                    ),
                  ),
                  Expanded(
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_outlined, size: 18),
                      title: Text(l10n.t('due_date'), style: theme.textTheme.bodySmall),
                      subtitle: Text(
                        _dueDate == null
                            ? '-'
                            : DateFormat.yMMMd(l10n.locale.languageCode).format(_dueDate!),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _dueDate ?? DateTime.now().add(const Duration(days: 30)),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _dueDate = d);
                      },
                    ),
                  ),
                ],
              ),
              TextFormField(
                controller: _purposeCtrl,
                decoration: InputDecoration(labelText: l10n.t('loan_purpose')),
              ),
              const SizedBox(height: 16),

              // Dynamic Allocations Section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.t('receiving_allocations'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  TextButton.icon(
                    onPressed: eligibleAccounts.isEmpty
                        ? null
                        : () {
                            setState(() {
                              // Pick a different account by default if possible
                              final usedIds = _rows.map((r) => r.accountId).toSet();
                              final nextAcc = eligibleAccounts.firstWhere(
                                (a) => !usedIds.contains(a.id),
                                orElse: () => eligibleAccounts.first,
                              );
                              _addRow(defaultAccountId: nextAcc.id);
                            });
                          },
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(l10n.t('add_allocation')),
                  ),
                ],
              ),
              if (eligibleAccounts.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.expenseSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'No active $_currency accounts found. Create an active $_currency account first.',
                    style: const TextStyle(color: AppColors.expense, fontSize: 13),
                  ),
                ),

              // Remaining Unallocated Banner
              if (_parsedTotal > Decimal.zero) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isMatched ? Icons.check_circle_outline : Icons.info_outline,
                        color: statusColor,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          statusText,
                          style: TextStyle(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              for (int i = 0; i < _rows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  initialValue: eligibleAccounts.any((a) => a.id == _rows[i].accountId)
                                      ? _rows[i].accountId
                                      : null,
                                  decoration: InputDecoration(
                                    labelText: '${l10n.t('account')} #${i + 1}',
                                    isDense: true,
                                  ),
                                  items: eligibleAccounts
                                      .map((a) => DropdownMenuItem(
                                            value: a.id,
                                            child: Text(a.name, overflow: TextOverflow.ellipsis),
                                          ))
                                      .toList(),
                                  onChanged: (v) => setState(() => _rows[i].accountId = v),
                                  validator: (v) => v == null ? l10n.t('required_field') : null,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _rows[i].amountCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: l10n.t('amount'),
                                    isDense: true,
                                  ),
                                  validator: (v) {
                                    final dec = _tryParseDecimal(v ?? '');
                                    if (dec == null || dec <= Decimal.zero) {
                                      return l10n.t('invalid_amount');
                                    }
                                    return null;
                                  },
                                ),
                              ),
                              if (_rows.length > 1)
                                IconButton(
                                  tooltip: l10n.t('delete'),
                                  onPressed: () => _removeRow(i),
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: AppColors.expense,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _rows[i].noteCtrl,
                            decoration: InputDecoration(
                              labelText: l10n.t('allocation_note'),
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(_error!, style: const TextStyle(color: AppColors.expense, fontSize: 13)),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _canSubmit(eligibleAccounts) ? () => _submit(eligibleAccounts) : null,
                icon: const Icon(Icons.check_rounded),
                label: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(l10n.t('receive_loan')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
