import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../accounts/domain/account_model.dart';
import '../../auth/data/auth_repository.dart';
import '../../categories/data/categories_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../sync/domain/sync_operation.dart';
import '../data/transactions_repository.dart';
import '../domain/transaction_model.dart';

class AddTransactionSheet extends ConsumerStatefulWidget {
  const AddTransactionSheet({
    super.key,
    this.preselectedAccountId,
    this.preselectedProjectId,
    this.existing,
  });

  final String? preselectedAccountId;
  final String? preselectedProjectId;
  final TransactionRecord? existing;

  @override
  ConsumerState<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String? _accountId;
  String? _destAccountId;
  String? _categoryId;
  String? _projectId;
  AdjustmentDirection _adjDirection = AdjustmentDirection.increase;
  DateTime _entryDate = DateTime.now();

  Uint8List? _attachmentBytes;
  String? _attachmentName;
  String? _attachmentMime;

  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final initialTab = switch (ex?.entryType) {
      JournalEntryType.income => 1,
      JournalEntryType.transfer => 2,
      JournalEntryType.adjustment => 3,
      _ => 0,
    };
    _tabCtrl = TabController(length: 4, initialIndex: initialTab, vsync: this);
    _tabCtrl.addListener(() {
      if (!_tabCtrl.indexIsChanging) {
        setState(() {
          if (ex == null || _tabCtrl.index != initialTab) {
            _categoryId = null;
          }
          _error = null;
        });
      }
    });

    if (ex != null) {
      _amountCtrl.text = ex.amount.amount.toStringAsFixed(2);
      if (ex.feeAmount.isPositive) {
        _feeCtrl.text = ex.feeAmount.amount.toStringAsFixed(2);
      }
      _descCtrl.text = ex.description;
      _notesCtrl.text = ex.notes ?? '';
      _accountId = ex.accountId;
      _destAccountId = ex.counterpartyAccountId;
      _categoryId = ex.categoryId;
      _projectId = ex.projectId;
      _entryDate = ex.entryDate.toLocal();
    } else {
      _accountId = widget.preselectedAccountId;
      _projectId = widget.preselectedProjectId;
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _amountCtrl.dispose();
    _feeCtrl.dispose();
    _descCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAttachment() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final ext = (file.extension ?? '').toLowerCase();
    final mime = switch (ext) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    setState(() {
      _attachmentBytes = bytes;
      _attachmentName = file.name;
      _attachmentMime = mime;
    });
  }

  Future<void> _submit(List<FinancialAccount> accounts) async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final selectedAccId = _accountId ?? (accounts.isNotEmpty ? accounts.first.id : null);
    if (selectedAccId == null) {
      setState(() => _error = 'Please create a financial account first.');
      return;
    }

    final acc = accounts.firstWhere((a) => a.id == selectedAccId);
    final amount = Money.parse(_amountCtrl.text, currencyCode: acc.currencyCode);
    if (!amount.isPositive) {
      setState(() => _error = 'Amount must be greater than zero.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(transactionsRepositoryProvider);

      if (_isEditing) {
        final targetType = switch (_tabCtrl.index) {
          1 => JournalEntryType.income,
          2 => JournalEntryType.transfer,
          3 => JournalEntryType.adjustment,
          _ => JournalEntryType.expense,
        };
        Money fee = Money.zero(currencyCode: acc.currencyCode);
        if (targetType == JournalEntryType.transfer) {
          if (_destAccountId == null || _destAccountId == acc.id) {
            throw Exception('Select a distinct destination account.');
          }
          final dst = accounts.firstWhere((a) => a.id == _destAccountId);
          if (dst.currencyCode != acc.currencyCode) {
            throw Exception(
              'Currency mismatch (${acc.currencyCode} -> ${dst.currencyCode}).',
            );
          }
          if (_feeCtrl.text.trim().isNotEmpty) {
            fee = Money.parse(_feeCtrl.text, currencyCode: acc.currencyCode);
          }
        }

        final newEntryId = await repo.editTransaction(
          entryId: widget.existing!.id,
          entryType: targetType,
          accountId: acc.id,
          amount: amount,
          counterpartyAccountId: targetType == JournalEntryType.transfer ? _destAccountId : null,
          feeAmount: fee,
          categoryId:
              (targetType == JournalEntryType.expense || targetType == JournalEntryType.income)
                  ? _categoryId
                  : null,
          projectId: targetType == JournalEntryType.expense ? _projectId : null,
          adjustmentDirection: _adjDirection,
          entryDate: _entryDate,
          description: _descCtrl.text,
          notes: _notesCtrl.text,
        );

        if (_attachmentBytes != null && _attachmentName != null && _attachmentMime != null) {
          await repo.uploadAttachment(
            userId: user.id,
            journalEntryId: newEntryId,
            fileName: _attachmentName!,
            mimeType: _attachmentMime!,
            bytes: _attachmentBytes!,
          );
        }

        invalidateFinancialProviders(ref);
        if (mounted) Navigator.of(context).pop(true);
        return;
      }

      late final SyncOperation op;

      switch (_tabCtrl.index) {
        case 0: // Expense
          op = await repo.postExpense(
            userId: user.id,
            accountId: acc.id,
            amount: amount,
            categoryId: _categoryId,
            projectId: _projectId,
            entryDate: _entryDate,
            description: _descCtrl.text,
            notes: _notesCtrl.text,
          );
        case 1: // Income
          op = await repo.postIncome(
            userId: user.id,
            accountId: acc.id,
            amount: amount,
            categoryId: _categoryId,
            entryDate: _entryDate,
            description: _descCtrl.text,
            notes: _notesCtrl.text,
          );
        case 2: // Transfer
          if (_destAccountId == null || _destAccountId == acc.id) {
            throw Exception('Select a distinct destination account.');
          }
          final dst = accounts.firstWhere((a) => a.id == _destAccountId);
          if (dst.currencyCode != acc.currencyCode) {
            throw Exception(
              'Currency mismatch (${acc.currencyCode} -> ${dst.currencyCode}). Use same-currency accounts or record an explicit conversion.',
            );
          }
          final fee = _feeCtrl.text.trim().isEmpty
              ? Money.zero(currencyCode: acc.currencyCode)
              : Money.parse(_feeCtrl.text, currencyCode: acc.currencyCode);
          op = await repo.postTransfer(
            userId: user.id,
            sourceAccountId: acc.id,
            destinationAccountId: dst.id,
            amount: amount,
            feeAmount: fee,
            entryDate: _entryDate,
            description: _descCtrl.text,
            notes: _notesCtrl.text,
          );
        default: // Adjustment
          op = await repo.postAdjustment(
            userId: user.id,
            accountId: acc.id,
            amount: amount,
            direction: _adjDirection,
            reason: _descCtrl.text,
            entryDate: _entryDate,
          );
      }

      // If synced online and an attachment was selected, upload it linked to the posted entry
      if (op.status == SyncOpStatus.synced &&
          _attachmentBytes != null &&
          _attachmentName != null &&
          _attachmentMime != null) {
        final recent = await repo.fetchTransactions(
          filter: const TransactionFilter(),
          page: 0,
          pageSize: 1,
        );
        if (recent.isNotEmpty) {
          await repo.uploadAttachment(
            userId: user.id,
            journalEntryId: recent.first.id,
            fileName: _attachmentName!,
            mimeType: _attachmentMime!,
            bytes: _attachmentBytes!,
          );
        }
      }

      invalidateFinancialProviders(ref);
      if (mounted) {
        Navigator.of(context).pop(true);
        if (op.status != SyncOpStatus.synced) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                op.status == SyncOpStatus.conflict
                    ? 'Sync conflict: ${op.lastError}'
                    : 'Saved locally — queued for offline sync.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final accountsAsync = ref.watch(activeAccountsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final activeProjectsAsync = ref.watch(activeProjectsProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: accountsAsync.when(
        loading: () => const SizedBox(height: 220, child: Center(child: CircularProgressIndicator())),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(activeAccountsProvider),
        ),
        data: (accounts) {
          if (accounts.isEmpty) {
            return EmptyStateView(
              icon: Icons.account_balance_wallet_outlined,
              title: l10n.t('no_accounts_title'),
              description: l10n.t('no_accounts_desc'),
            );
          }

          _accountId ??= accounts.first.id;
          final activeAcc = accounts.firstWhere(
            (a) => a.id == _accountId,
            orElse: () => accounts.first,
          );
          final categories = categoriesAsync.asData?.value ?? [];
          final filteredCats = _tabCtrl.index == 1
              ? categories.where((c) => c.type == CategoryType.income).toList()
              : categories.where((c) => c.type == CategoryType.expense).toList();
          final eligibleProjects = (activeProjectsAsync.asData?.value ?? [])
              .where((p) => p.currencyCode == activeAcc.currencyCode)
              .toList();
          if (activeProjectsAsync.hasValue &&
              _projectId != null &&
              !eligibleProjects.any((p) => p.id == _projectId)) {
            _projectId = null;
          }

          return SingleChildScrollView(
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
                        _isEditing ? l10n.t('edit_transaction') : l10n.t('add_transaction'),
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TabBar(
                    controller: _tabCtrl,
                    isScrollable: false,
                    tabs: [
                      Tab(text: l10n.t('expense')),
                      Tab(text: l10n.t('income')),
                      Tab(text: l10n.t('transfer')),
                      Tab(text: l10n.t('adjustment')),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                    decoration: InputDecoration(
                      labelText: '${l10n.t('amount')} (${activeAcc.currencyCode})',
                      prefixIcon: const Icon(Icons.attach_money),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return l10n.t('required_field');
                      try {
                        final m = Money.parse(v, currencyCode: activeAcc.currencyCode);
                        return m.isPositive ? null : l10n.t('invalid_amount');
                      } catch (_) {
                        return l10n.t('invalid_amount');
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: activeAcc.id,
                    decoration: InputDecoration(
                      labelText: _tabCtrl.index == 2
                          ? l10n.t('source_account')
                          : (_tabCtrl.index == 1
                              ? l10n.t('destination_account')
                              : l10n.t('account')),
                    ),
                    items: accounts
                        .map((a) => DropdownMenuItem(
                              value: a.id,
                              child: Text('${a.name} (${a.balance.format()})'),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _accountId = v),
                  ),
                  const SizedBox(height: 12),
                  if (_tabCtrl.index == 2) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _destAccountId,
                      decoration: InputDecoration(labelText: l10n.t('destination_account')),
                      items: accounts
                          .where((a) => a.id != activeAcc.id)
                          .map((a) => DropdownMenuItem(
                                value: a.id,
                                child: Text('${a.name} (${a.currencyCode})'),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _destAccountId = v),
                      validator: (v) => v == null ? l10n.t('required_field') : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _feeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: l10n.t('fee')),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_tabCtrl.index == 0 || _tabCtrl.index == 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _categoryId,
                      decoration: InputDecoration(labelText: l10n.t('category')),
                      items: filteredCats
                          .map((c) => DropdownMenuItem(
                                value: c.id,
                                child: Text(c.localizedName(l10n.isArabic)),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _categoryId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_tabCtrl.index == 0 && eligibleProjects.isNotEmpty) ...[
                    DropdownButtonFormField<String?>(
                      initialValue: _projectId,
                      decoration: InputDecoration(
                        labelText: l10n.t('project_optional'),
                        prefixIcon: const Icon(Icons.architecture_outlined),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('None')),
                        ...eligibleProjects.map(
                          (p) => DropdownMenuItem(value: p.id, child: Text(p.name)),
                        ),
                      ],
                      onChanged: (v) => setState(() => _projectId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_tabCtrl.index == 3) ...[
                    SegmentedButton<AdjustmentDirection>(
                      segments: [
                        ButtonSegment(
                          value: AdjustmentDirection.increase,
                          label: Text(l10n.t('increase')),
                          icon: const Icon(Icons.arrow_upward),
                        ),
                        ButtonSegment(
                          value: AdjustmentDirection.decrease,
                          label: Text(l10n.t('decrease')),
                          icon: const Icon(Icons.arrow_downward),
                        ),
                      ],
                      selected: {_adjDirection},
                      onSelectionChanged: (s) => setState(() => _adjDirection = s.first),
                    ),
                    const SizedBox(height: 12),
                  ],
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today_outlined),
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
                    controller: _descCtrl,
                    decoration: InputDecoration(
                      labelText: _tabCtrl.index == 3 ? l10n.t('reason') : l10n.t('description'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_tabCtrl.index != 3) ...[
                    TextFormField(
                      controller: _notesCtrl,
                      decoration: InputDecoration(labelText: l10n.t('notes')),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_tabCtrl.index == 0 || _tabCtrl.index == 1) ...[
                    OutlinedButton.icon(
                      onPressed: _pickAttachment,
                      icon: const Icon(Icons.attach_file),
                      label: Text(_attachmentName ?? l10n.t('attach_file')),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null) ...[
                    Text(_error!, style: const TextStyle(color: AppColors.expense, fontSize: 13)),
                    const SizedBox(height: 12),
                  ],
                  FilledButton(
                    onPressed: _saving ? null : () => _submit(accounts),
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(l10n.t('save')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
