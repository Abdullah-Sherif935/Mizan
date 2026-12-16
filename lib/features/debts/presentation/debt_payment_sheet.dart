import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../data/debts_repository.dart';

final _debtPaymentsProvider =
    FutureProvider.family<List<DebtPaymentRecord>, ({String id, String currency})>((ref, args) {
  return ref.watch(debtsRepositoryProvider).fetchPayments(args.id, args.currency);
});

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
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl.text = widget.debt.remainingAmount.amount.toStringAsFixed(2);
    _accountId = widget.debt.accountId;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    if (user == null || _accountId == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final amount = Money.parse(_amountCtrl.text, currencyCode: widget.debt.currencyCode);
      if (amount > widget.debt.remainingAmount) {
        throw Exception('Payment exceeds remaining balance (${widget.debt.remainingAmount.format()}).');
      }

      await ref.read(debtsRepositoryProvider).recordPayment(
            userId: user.id,
            debtId: widget.debt.id,
            accountId: _accountId!,
            amount: amount,
            paymentDate: DateTime.now(),
            notes: _notesCtrl.text,
          );
      invalidateFinancialProviders(ref);
      ref.invalidate(_debtPaymentsProvider((id: widget.debt.id, currency: widget.debt.currencyCode)));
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

    final paymentsAsync =
        ref.watch(_debtPaymentsProvider((id: debt.id, currency: debt.currencyCode)));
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
            const SizedBox(height: 14),
            if (canPay) ...[
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                      onPressed: _saving ? null : _submit,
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
