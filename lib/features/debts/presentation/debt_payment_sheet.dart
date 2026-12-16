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
import '../data/debts_repository.dart';

final _debtPaymentsProvider =
    FutureProvider.family<List<DebtPaymentRecord>, ({String id, String currency})>((ref, args) {
  return ref.watch(debtsRepositoryProvider).fetchPayments(args.id, args.currency);
});

final _debtAllocationsProvider =
    FutureProvider.family<List<DebtAllocationRecord>, String>((ref, debtId) {
  return ref.watch(debtsRepositoryProvider).fetchAllocations(debtId);
});

class _SplitLeg {
  _SplitLeg({this.accountId, String amount = ''}) : amountCtrl = TextEditingController(text: amount);
  String? accountId;
  final TextEditingController amountCtrl;
  void dispose() => amountCtrl.dispose();
}

class DebtPaymentSheet extends ConsumerStatefulWidget {
  const DebtPaymentSheet({super.key, required this.debt});
  final DebtRecord debt;

  @override
  ConsumerState<DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends ConsumerState<DebtPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String? _accountId;
  bool _splitMode = false;
  final List<_SplitLeg> _splitLegs = [];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl.text = widget.debt.remainingAmount.amount.toStringAsFixed(2);
    _accountId = widget.debt.accountId;
    _addSplitLeg();
  }

  void _addSplitLeg({String? accId}) {
    final leg = _SplitLeg(accountId: accId);
    leg.amountCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _splitLegs.add(leg);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    for (final l in _splitLegs) {
      l.dispose();
    }
    super.dispose();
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
      if (_splitMode) {
        final legs = <DebtAllocationInput>[];
        var total = Money.zero(currencyCode: widget.debt.currencyCode);
        for (final l in _splitLegs) {
          if (l.accountId == null) throw Exception('Select an account for every payment line.');
          final amt = Money.parse(l.amountCtrl.text, currencyCode: widget.debt.currencyCode);
          if (!amt.isPositive) throw Exception('All split amounts must be positive.');
          total = total + amt;
          legs.add(DebtAllocationInput(accountId: l.accountId!, amount: amt, note: _notesCtrl.text));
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
          paymentDate: DateTime.now(),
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
          paymentDate: DateTime.now(),
          notes: _notesCtrl.text,
        );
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
    final canPay = debt.status != DebtStatus.settled && debt.status != DebtStatus.cancelled;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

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
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${l10n.t('remaining_balance')}: ${debt.remainingAmount.format()} / ${debt.originalAmount.format()}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),

            // Original Receiving Allocations Breakdown (for multi-account loans)
            allocationsAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (allocs) {
                final receipts = allocs.where((a) => a.allocationType == 'receipt').toList();
                if (receipts.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.t('receiving_allocations'),
                            style: Theme.of(context)
                                .textTheme
                                .labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          ...receipts.map((r) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        r.referenceNote != null
                                            ? '${r.accountName ?? ''} (${r.referenceNote})'
                                            : (r.accountName ?? ''),
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ),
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

            const SizedBox(height: 14),
            if (canPay) ...[
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(l10n.t('split_repayment_mode')),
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
                            if (m > debt.remainingAmount) return 'Exceeds remaining balance';
                            return null;
                          } catch (_) {
                            return l10n.t('invalid_amount');
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: accounts.any((a) => a.id == _accountId) ? _accountId : null,
                        decoration: InputDecoration(labelText: l10n.t('account')),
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
                            'Total: ${Money.fromDecimal(_splitTotal, currencyCode: debt.currencyCode).format()}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _splitTotal > debt.remainingAmount.amount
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
                                  initialValue: accounts.any((a) => a.id == _splitLegs[i].accountId)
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
                                  icon: const Icon(Icons.remove_circle_outline,
                                      color: AppColors.expense),
                                ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _notesCtrl,
                      decoration: InputDecoration(labelText: l10n.t('notes')),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: AppColors.expense, fontSize: 13)),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _saving ? null : () => _submit(accounts),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(l10n.t('record_payment')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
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
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No payments recorded yet.'),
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
