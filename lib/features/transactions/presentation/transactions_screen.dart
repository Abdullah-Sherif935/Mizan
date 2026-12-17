import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../categories/data/categories_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../reports/data/export_service.dart';
import '../data/transactions_repository.dart';
import '../domain/transaction_model.dart';
import 'add_transaction_sheet.dart';
import 'transaction_detail_sheet.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const int _pageSize = 25;

  late TransactionFilter _filter;
  DashboardPeriodMode _periodMode = DashboardPeriodMode.monthly;
  late int _periodYear;
  late int _periodMonth;
  final _searchCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _maxCtrl = TextEditingController();

  final List<TransactionRecord> _items = [];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _periodYear = now.year;
    _periodMonth = now.month;
    _filter = TransactionFilter(year: now.year, month: now.month);
    _load(reset: true);
  }

  void _setPeriodMode(DashboardPeriodMode mode) {
    setState(() {
      _periodMode = mode;
      _filter = mode == DashboardPeriodMode.monthly
          ? _filter.copyWith(year: _periodYear, month: _periodMonth, clearRange: true)
          : _filter.copyWith(year: _periodYear, clearMonth: true, clearRange: true);
    });
    _load(reset: true);
  }

  void _previousPeriod() {
    setState(() {
      if (_periodMode == DashboardPeriodMode.yearly) {
        _periodYear--;
        _filter = _filter.copyWith(year: _periodYear, clearMonth: true, clearRange: true);
      } else {
        if (_periodMonth == 1) {
          _periodYear--;
          _periodMonth = 12;
        } else {
          _periodMonth--;
        }
        _filter = _filter.copyWith(year: _periodYear, month: _periodMonth, clearRange: true);
      }
    });
    _load(reset: true);
  }

  void _nextPeriod() {
    setState(() {
      if (_periodMode == DashboardPeriodMode.yearly) {
        _periodYear++;
        _filter = _filter.copyWith(year: _periodYear, clearMonth: true, clearRange: true);
      } else {
        if (_periodMonth == 12) {
          _periodYear++;
          _periodMonth = 1;
        } else {
          _periodMonth++;
        }
        _filter = _filter.copyWith(year: _periodYear, month: _periodMonth, clearRange: true);
      }
    });
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 0;
        _hasMore = true;
        _items.clear();
      }
    });

    try {
      final fetched = await ref.read(transactionsRepositoryProvider).fetchTransactions(
            filter: _filter,
            page: _page,
            pageSize: _pageSize,
          );
      if (mounted) {
        setState(() {
          _items.addAll(fetched);
          _page++;
          _hasMore = fetched.length == _pageSize;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openFilterSheet() async {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.read(accountsListProvider).asData?.value ?? [];
    final categories = ref.read(categoriesProvider).asData?.value ?? [];
    _minCtrl.text = _filter.minAmount ?? '';
    _maxCtrl.text = _filter.maxAmount ?? '';

    var draft = _filter;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.t('filters'),
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      TextButton(
                        onPressed: () {
                          final now = DateTime.now();
                          _minCtrl.clear();
                          _maxCtrl.clear();
                          setSheetState(() {
                            draft = TransactionFilter(year: now.year, month: now.month);
                          });
                        },
                        child: Text(l10n.t('clear_filters')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          initialValue: draft.year,
                          decoration: const InputDecoration(labelText: 'Year'),
                          items: [
                            const DropdownMenuItem<int?>(value: null, child: Text('All')),
                            for (int y = DateTime.now().year + 1; y >= 2020; y--)
                              DropdownMenuItem<int?>(value: y, child: Text('$y')),
                          ],
                          onChanged: (v) => setSheetState(() {
                            draft = draft.copyWith(
                              year: v,
                              clearYear: v == null,
                              clearRange: true,
                            );
                          }),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          initialValue: draft.month,
                          decoration: const InputDecoration(labelText: 'Month'),
                          items: [
                            const DropdownMenuItem<int?>(value: null, child: Text('All')),
                            for (int m = 1; m <= 12; m++)
                              DropdownMenuItem<int?>(
                                value: m,
                                child: Text(DateFormat.MMM(l10n.locale.languageCode).format(DateTime(2026, m))),
                              ),
                          ],
                          onChanged: (v) => setSheetState(() {
                            draft = draft.copyWith(
                              month: v,
                              clearMonth: v == null,
                              clearRange: true,
                            );
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDateRangePicker(
                        context: ctx,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setSheetState(() {
                          draft = draft.copyWith(
                            startDate: picked.start,
                            endDate: picked.end,
                            clearYear: true,
                            clearMonth: true,
                          );
                        });
                      }
                    },
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      draft.startDate != null && draft.endDate != null
                          ? '${DateFormat.yMd().format(draft.startDate!)} - ${DateFormat.yMd().format(draft.endDate!)}'
                          : l10n.t('custom_range'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: draft.accountId,
                    decoration: InputDecoration(labelText: l10n.t('account')),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text(l10n.t('all_accounts'))),
                      ...accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))),
                    ],
                    onChanged: (v) => setSheetState(() {
                      draft = draft.copyWith(accountId: v, clearAccount: v == null);
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<JournalEntryType?>(
                    initialValue: draft.entryType,
                    decoration: InputDecoration(labelText: l10n.t('all_types')),
                    items: [
                      DropdownMenuItem<JournalEntryType?>(value: null, child: Text(l10n.t('all_types'))),
                      ...JournalEntryType.values.map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.dbValue)),
                      ),
                    ],
                    onChanged: (v) => setSheetState(() {
                      draft = draft.copyWith(entryType: v, clearType: v == null);
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: draft.categoryId,
                    decoration: InputDecoration(labelText: l10n.t('category')),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text(l10n.t('all_categories'))),
                      ...categories.map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.localizedName(l10n.isArabic)),
                        ),
                      ),
                    ],
                    onChanged: (v) => setSheetState(() {
                      draft = draft.copyWith(categoryId: v, clearCategory: v == null);
                    }),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _minCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: l10n.t('min_amount')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _maxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: l10n.t('max_amount')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<TransactionSortOrder>(
                    initialValue: draft.sortOrder,
                    decoration: const InputDecoration(labelText: 'Sort'),
                    items: [
                      DropdownMenuItem(value: TransactionSortOrder.dateDesc, child: Text(l10n.t('sort_newest'))),
                      DropdownMenuItem(value: TransactionSortOrder.dateAsc, child: Text(l10n.t('sort_oldest'))),
                      DropdownMenuItem(value: TransactionSortOrder.amountDesc, child: Text(l10n.t('sort_highest'))),
                      DropdownMenuItem(value: TransactionSortOrder.amountAsc, child: Text(l10n.t('sort_lowest'))),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => draft = draft.copyWith(sortOrder: v));
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.t('show_cancelled_audit')),
                    value: draft.includeReversed,
                    onChanged: (v) =>
                        setSheetState(() => draft = draft.copyWith(includeReversed: v)),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () {
                      setState(() {
                        _filter = draft.copyWith(
                          minAmount: _minCtrl.text.trim().isEmpty ? null : _minCtrl.text.trim(),
                          maxAmount: _maxCtrl.text.trim().isEmpty ? null : _maxCtrl.text.trim(),
                          clearAmounts: _minCtrl.text.trim().isEmpty && _maxCtrl.text.trim().isEmpty,
                        );
                        if (_filter.year != null) {
                          _periodYear = _filter.year!;
                          if (_filter.month != null) {
                            _periodMonth = _filter.month!;
                            _periodMode = DashboardPeriodMode.monthly;
                          } else {
                            _periodMode = DashboardPeriodMode.yearly;
                          }
                        }
                      });
                      Navigator.of(ctx).pop();
                      _load(reset: true);
                    },
                    child: Text(l10n.t('confirm')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    // Automatically refresh paginated transaction list whenever any ledger mutation occurs
    ref.listen<int>(transactionsRevisionProvider, (prev, next) {
      if (prev != null && prev != next) {
        _load(reset: true);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('transactions_title')),
        actions: [
          IconButton(
            tooltip: l10n.t('export_pdf'),
            onPressed: _items.isEmpty
                ? null
                : () {
                    final periodText = _filter.startDate != null && _filter.endDate != null
                        ? '${DateFormat('yyyy-MM-dd').format(_filter.startDate!)} - ${DateFormat('yyyy-MM-dd').format(_filter.endDate!)}'
                        : (_filter.year != null && _filter.month != null
                            ? DateFormat.yMMMM(l10n.locale.languageCode)
                                .format(DateTime(_filter.year!, _filter.month!))
                            : (_filter.year != null
                                ? '${_filter.year}'
                                : (l10n.isArabic ? 'كل الفترات' : 'All Periods')));
                    const ExportService().shareTransactionsPdf(
                      transactions: _items,
                      filterSummary: periodText,
                      isArabic: l10n.isArabic,
                    );
                  },
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: l10n.t('filters'),
            onPressed: _openFilterSheet,
            icon: const Icon(Icons.tune_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: MizanPeriodSwitcherBar(
              mode: _periodMode,
              periodLabel: _filter.startDate != null && _filter.endDate != null
                  ? '${DateFormat.MMMd(l10n.locale.languageCode).format(_filter.startDate!)} - ${DateFormat.MMMd(l10n.locale.languageCode).format(_filter.endDate!)}'
                  : (_periodMode == DashboardPeriodMode.monthly
                      ? DateFormat.yMMMM(l10n.locale.languageCode)
                          .format(DateTime(_periodYear, _periodMonth))
                      : '$_periodYear'),
              onModeChanged: _setPeriodMode,
              onPrevious: _previousPeriod,
              onNext: _nextPeriod,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: l10n.t('search_transactions'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _filter = _filter.copyWith(searchQuery: ''));
                          _load(reset: true);
                        },
                        icon: const Icon(Icons.clear),
                      )
                    : null,
              ),
              onSubmitted: (value) {
                setState(() => _filter = _filter.copyWith(searchQuery: value));
                _load(reset: true);
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(reset: true),
              child: _error != null && _items.isEmpty
                  ? ErrorStateView(message: _error!, onRetry: () => _load(reset: true))
                  : _items.isEmpty && !_loading
                      ? EmptyStateView(
                          icon: Icons.receipt_long_outlined,
                          title: l10n.t('no_transactions_title'),
                          description: l10n.t('no_transactions_desc'),
                          actionLabel: l10n.t('add_transaction'),
                          onAction: () async {
                            await showModalBottomSheet<void>(
                              context: context,
                              useRootNavigator: true,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) => const AddTransactionSheet(),
                            );
                            _load(reset: true);
                          },
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                          itemCount: _items.length + (_hasMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index == _items.length) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Center(
                                  child: _loading
                                      ? const CircularProgressIndicator()
                                      : OutlinedButton(
                                          onPressed: () => _load(reset: false),
                                          child: Text(l10n.t('load_more')),
                                        ),
                                ),
                              );
                            }

                            final t = _items[index];
                            final isIncome = t.entryType == JournalEntryType.income ||
                                t.entryType == JournalEntryType.debtCollection ||
                                t.entryType == JournalEntryType.debtBorrowed;
                            final isTransfer = t.entryType == JournalEntryType.transfer;
                            final isNeutral = t.entryType == JournalEntryType.openingBalance ||
                                t.entryType == JournalEntryType.adjustment ||
                                t.entryType == JournalEntryType.reversal;
                            final color = isNeutral
                                ? AppColors.primary
                                : (isTransfer
                                    ? AppColors.transfer
                                    : (isIncome ? AppColors.income : AppColors.expense));
                            final icon = isNeutral
                                ? Icons.tune_rounded
                                : (isTransfer
                                    ? Icons.swap_horiz_rounded
                                    : (isIncome
                                        ? Icons.south_west_rounded
                                        : Icons.north_east_rounded));

                            return MizanFadeSlide(
                              delayMs: (index % 8) * 30,
                              offsetY: 8,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: MizanCard(
                                onTap: () async {
                                  final changed = await showModalBottomSheet<bool>(
                                    context: context,
                                    useRootNavigator: true,
                                    isScrollControlled: true,
                                    useSafeArea: true,
                                    builder: (_) => TransactionDetailSheet(transaction: t),
                                  );
                                  if (changed == true) _load(reset: true);
                                },
                                child: Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(icon, color: color, size: 22),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  t.description.isEmpty
                                                      ? t.entryType.dbValue
                                                      : t.description,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.titleSmall?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                    decoration: t.isReversed
                                                        ? TextDecoration.lineThrough
                                                        : null,
                                                  ),
                                                ),
                                              ),
                                              if (t.isReversed) ...[
                                                const SizedBox(width: 6),
                                                Text(
                                                  l10n.t('reversed_badge'),
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.expense,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              if (t.accountName != null)
                                                t.counterpartyAccountName != null
                                                    ? '${t.accountName} → ${t.counterpartyAccountName}'
                                                    : t.accountName!,
                                              if (t.categoryName != null)
                                                (l10n.isArabic && t.categoryNameAr != null)
                                                    ? t.categoryNameAr!
                                                    : t.categoryName!,
                                              DateFormat.MMMd(l10n.locale.languageCode)
                                                  .format(t.entryDate.toLocal()),
                                            ].join(' • '),
                                            style: theme.textTheme.bodySmall?.copyWith(
                                              color: theme.colorScheme.onSurfaceVariant,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                      AmountText(
                                        money: t.amount,
                                        color: color,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
    );
  }
}
