import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/accounts_repository.dart';
import '../domain/account_model.dart';

class AccountFormSheet extends ConsumerStatefulWidget {
  const AccountFormSheet({super.key, this.existing});

  final FinancialAccount? existing;

  @override
  ConsumerState<AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends ConsumerState<AccountFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _openingCtrl;
  late final TextEditingController _creditLimitCtrl;
  late final TextEditingController _institutionCtrl;
  late final TextEditingController _notesCtrl;

  late FinancialAccountType _type;
  late String _currency;
  late String _colorHex;
  late bool _includeInNetWorth;
  bool _saving = false;
  String? _error;

  static const _palette = [
    '#0F766E',
    '#0284C7',
    '#7C3AED',
    '#D97706',
    '#DC2626',
    '#059669',
    '#334155',
    '#DB2777',
  ];

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final acc = widget.existing;
    final defaultCur = ref.read(preferencesProvider).defaultCurrency;
    _nameCtrl = TextEditingController(text: acc?.name ?? '');
    _openingCtrl = TextEditingController(text: acc?.openingBalance.toDbString() ?? '0');
    _creditLimitCtrl = TextEditingController(
      text: acc?.creditLimit != null ? acc!.creditLimit!.toDbString() : '',
    );
    _institutionCtrl = TextEditingController(text: acc?.institutionName ?? '');
    _notesCtrl = TextEditingController(text: acc?.notes ?? '');
    _type = acc?.type ?? FinancialAccountType.bank;
    _currency = acc?.currencyCode ?? defaultCur;
    _colorHex = acc?.colorHex ?? '#0F766E';
    _includeInNetWorth = acc?.includeInNetWorth ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _openingCtrl.dispose();
    _creditLimitCtrl.dispose();
    _institutionCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(accountsRepositoryProvider);
      final creditLimit = _creditLimitCtrl.text.trim().isEmpty
          ? null
          : Money.parse(_creditLimitCtrl.text, currencyCode: _currency);

      if (_isEditing) {
        await repo.updateAccount(
          accountId: widget.existing!.id,
          name: _nameCtrl.text,
          type: _type,
          creditLimit: creditLimit,
          institutionName: _institutionCtrl.text,
          colorHex: _colorHex,
          notes: _notesCtrl.text,
          includeInNetWorth: _includeInNetWorth,
        );
      } else {
        final opening = _openingCtrl.text.trim().isEmpty
            ? Money.zero(currencyCode: _currency)
            : Money.parse(_openingCtrl.text, currencyCode: _currency);
        await repo.createAccount(
          name: _nameCtrl.text,
          type: _type,
          currencyCode: _currency,
          openingBalance: opening,
          isLiability: _type == FinancialAccountType.creditCard,
          creditLimit: creditLimit,
          institutionName: _institutionCtrl.text,
          colorHex: _colorHex,
          notes: _notesCtrl.text,
          includeInNetWorth: _includeInNetWorth,
        );
      }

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
                    _isEditing ? l10n.t('edit_account') : l10n.t('add_account'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(labelText: l10n.t('account_name')),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? l10n.t('required_field') : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<FinancialAccountType>(
                      initialValue: _type,
                      decoration: InputDecoration(labelText: l10n.t('account_type')),
                      items: FinancialAccountType.values
                          .map((t) => DropdownMenuItem(
                                value: t,
                                child: Text(accountTypeLabel(l10n, t)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _type = v);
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
                      onChanged: _isEditing
                          ? null
                          : (v) {
                              if (v != null) setState(() => _currency = v);
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_isEditing) ...[
                TextFormField(
                  controller: _openingCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: InputDecoration(
                    labelText: l10n.t('opening_balance'),
                    helperText: _type == FinancialAccountType.creditCard
                        ? (l10n.isArabic
                            ? 'أدخل قيمة سالبة إذا كان عليك رصيد مستحق حالياً (مثال: -2500)'
                            : 'Enter negative value if you currently owe a balance (e.g. -2500)')
                        : (l10n.isArabic
                            ? 'يدعم الرصيد الافتتاحي الموجب أو السالب (السحب على المكشوف)'
                            : 'Supports positive or negative (overdraft) starting balance'),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    try {
                      Money.parse(v, currencyCode: _currency);
                      return null;
                    } catch (_) {
                      return 'Invalid decimal number';
                    }
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (_type == FinancialAccountType.creditCard) ...[
                TextFormField(
                  controller: _creditLimitCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: l10n.t('credit_limit')),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _institutionCtrl,
                decoration: InputDecoration(labelText: l10n.t('institution')),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _palette.map((hex) {
                  final color = AppColors.parseHex(hex);
                  final selected = _colorHex == hex;
                  return InkWell(
                    onTap: () => setState(() => _colorHex = hex),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(
                                color: Theme.of(context).colorScheme.onSurface,
                                width: 3,
                              )
                            : null,
                      ),
                      child: selected ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.t('include_in_net_worth')),
                value: _includeInNetWorth,
                onChanged: (v) => setState(() => _includeInNetWorth = v),
              ),
              TextFormField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: InputDecoration(labelText: l10n.t('notes')),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.expense, fontSize: 13)),
              ],
              const SizedBox(height: 18),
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
