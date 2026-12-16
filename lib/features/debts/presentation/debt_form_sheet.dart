import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/debts_repository.dart';

class DebtFormSheet extends ConsumerStatefulWidget {
  const DebtFormSheet({super.key, this.initialDirection = DebtDirection.iOwe});
  final DebtDirection initialDirection;

  @override
  ConsumerState<DebtFormSheet> createState() => _DebtFormSheetState();
}

class _DebtFormSheetState extends ConsumerState<DebtFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _counterpartyCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  late DebtDirection _direction;
  late String _currency;
  String? _accountId;
  DateTime? _dueDate;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _direction = widget.initialDirection;
    _currency = ref.read(preferencesProvider).defaultCurrency;
  }

  @override
  void dispose() {
    _counterpartyCtrl.dispose();
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final accounts = ref.read(activeAccountsProvider).asData?.value ?? [];
      var currency = _currency;
      if (_accountId != null) {
        final match = accounts.where((a) => a.id == _accountId);
        if (match.isNotEmpty) currency = match.first.currencyCode;
      }

      final amount = Money.parse(_amountCtrl.text, currencyCode: currency);
      await ref.read(debtsRepositoryProvider).createDebt(
            userId: user.id,
            direction: _direction,
            counterpartyName: _counterpartyCtrl.text,
            amount: amount,
            accountId: _accountId,
            dueDate: _dueDate,
            notes: _notesCtrl.text,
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
    final accounts = ref.watch(activeAccountsProvider).asData?.value ?? [];
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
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
                  Text(
                    l10n.t('add_debt'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<DebtDirection>(
                segments: [
                  ButtonSegment(
                    value: DebtDirection.iOwe,
                    label: Text(l10n.t('money_i_owe')),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  ButtonSegment(
                    value: DebtDirection.owedToMe,
                    label: Text(l10n.t('money_owed_to_me')),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: (s) => setState(() => _direction = s.first),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _counterpartyCtrl,
                decoration: InputDecoration(labelText: l10n.t('counterparty')),
                validator: (v) => (v == null || v.trim().isEmpty) ? l10n.t('required_field') : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: l10n.t('original_amount')),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return l10n.t('required_field');
                        try {
                          return Money.parse(v, currencyCode: _currency).isPositive
                              ? null
                              : l10n.t('invalid_amount');
                        } catch (_) {
                          return l10n.t('invalid_amount');
                        }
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
                      onChanged: _accountId != null
                          ? null
                          : (v) {
                              if (v != null) setState(() => _currency = v);
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _accountId,
                decoration: InputDecoration(labelText: l10n.t('link_account_optional')),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('None (Pre-existing debt)')),
                  ...accounts.map((a) => DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.currencyCode})'),
                      )),
                ],
                onChanged: (v) {
                  setState(() {
                    _accountId = v;
                    if (v != null) {
                      final acc = accounts.firstWhere((a) => a.id == v);
                      _currency = acc.currencyCode;
                    }
                  });
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text(l10n.t('due_date')),
                subtitle: Text(
                  _dueDate == null
                      ? '-'
                      : DateFormat.yMMMd(l10n.locale.languageCode).format(_dueDate!),
                ),
                trailing: TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _dueDate ?? DateTime.now().add(const Duration(days: 30)),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) setState(() => _dueDate = picked);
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
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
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
