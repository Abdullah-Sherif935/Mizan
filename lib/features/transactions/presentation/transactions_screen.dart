import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../accounts/data/accounts_repository.dart';
import '../../categories/data/categories_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../projects/domain/project_icons.dart';
import '../../reports/data/export_service.dart';
import '../../settings/presentation/preferences_controller.dart';
import '../data/transactions_repository.dart';
import '../domain/transaction_model.dart';
import 'add_transaction_sheet.dart';
import 'transaction_detail_sheet.dart';

enum _TransactionsPeriodMode { monthly, yearly, all }

const String kUnassignedProjectFilterValue = '__unassigned_project__';

class PendingTransactionFilterNotifier extends Notifier<TransactionFilter?> {
  @override
  TransactionFilter? build() => null;

  void setFilter(TransactionFilter? filter) => state = filter;
}

/// One-shot filter handoff used when jumping to Transactions from Home charts (e.g. "Other Expenses").
final pendingTransactionFilterProvider =
    NotifierProvider<PendingTransactionFilterNotifier, TransactionFilter?>(
  PendingTransactionFilterNotifier.new,
);

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const int _pageSize = 25;

  late TransactionFilter _filter;
  _TransactionsPeriodMode _periodMode = _TransactionsPeriodMode.monthly;
  late int _periodYear;
  late int _periodMonth;
  final _searchCtrl = TextEditingController();
  final _minCtrl = TextEditingController();
  final _maxCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<TransactionRecord> _items = [];
  FilteredTransactionTotals _totals = FilteredTransactionTotals.zero();
  int _page = 0;
  int _requestSeq = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _periodYear = now.year;
    _periodMonth = now.month;
    final pending = ref.read(pendingTransactionFilterProvider);
    if (pending != null) {
      _applyIncomingFilter(pending, notifyState: false);
      Future.microtask(() => ref.read(pendingTransactionFilterProvider.notifier).setFilter(null));
    } else {
      _filter = TransactionFilter(year: now.year, month: now.month);
    }
    _load(reset: true);
  }

  void _applyIncomingFilter(TransactionFilter incoming, {bool notifyState = true}) {
    final _TransactionsPeriodMode nextMode;
    if (incoming.year == null && incoming.month == null && incoming.startDate == null) {
      nextMode = _TransactionsPeriodMode.all;
    } else if (incoming.month == null) {
      nextMode = _TransactionsPeriodMode.yearly;
    } else {
      nextMode = _TransactionsPeriodMode.monthly;
    }
    void apply() {
      _periodMode = nextMode;
      if (incoming.year != null) _periodYear = incoming.year!;
      if (incoming.month != null) _periodMonth = incoming.month!;
      _filter = incoming;
    }
    if (notifyState) {
      setState(apply);
      _load(reset: true);
    } else {
      apply();
    }
  }

  void _setPeriodMode(_TransactionsPeriodMode mode) {
    setState(() {
      _periodMode = mode;
      switch (mode) {
        case _TransactionsPeriodMode.monthly:
          _filter = _filter.copyWith(
            year: _periodYear,
            month: _periodMonth,
            clearRange: true,
          );
        case _TransactionsPeriodMode.yearly:
          _filter = _filter.copyWith(
            year: _periodYear,
            clearMonth: true,
            clearRange: true,
          );
        case _TransactionsPeriodMode.all:
          _filter = _filter.copyWith(
            clearYear: true,
            clearMonth: true,
            clearRange: true,
          );
      }
    });
    _load(reset: true);
  }

  void _previousPeriod() {
    if (_periodMode == _TransactionsPeriodMode.all) return;
    setState(() {
      if (_periodMode == _TransactionsPeriodMode.yearly) {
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
    if (_periodMode == _TransactionsPeriodMode.all) return;
    setState(() {
      if (_periodMode == _TransactionsPeriodMode.yearly) {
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
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false, bool preserveScroll = false}) async {
    if (!reset && _loading) return;
    final reqId = ++_requestSeq;
    final currency = ref.read(preferencesProvider).defaultCurrency;
    final savedOffset = (preserveScroll && _scrollCtrl.hasClients) ? _scrollCtrl.offset : 0.0;
    final fetchCount = (preserveScroll && _items.length > _pageSize)
        ? (((_items.length + _pageSize - 1) ~/ _pageSize) * _pageSize)
        : _pageSize;

    setState(() {
      _loading = true;
      _error = null;
      if (reset && !preserveScroll) {
        _page = 0;
        _hasMore = true;
        _items.clear();
      }
    });

    try {
      final repo = ref.read(transactionsRepositoryProvider);
      if (reset) {
        final results = await Future.wait<Object>([
          repo.fetchTransactions(
            filter: _filter,
            page: 0,
            pageSize: fetchCount,
          ),
          repo.fetchFilteredTotals(
            filter: _filter,
            currencyCode: currency,
          ),
        ]);
        if (!mounted || reqId != _requestSeq) return;
        final fetched = results[0] as List<TransactionRecord>;
        final totals = results[1] as FilteredTransactionTotals;
        setState(() {
          _items
            ..clear()
            ..addAll(fetched);
          _totals = totals;
          _page = (fetched.length / _pageSize).ceil().clamp(1, 1 << 20);
          _hasMore = fetched.length == fetchCount;
        });
        if (preserveScroll && savedOffset > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scrollCtrl.hasClients) {
              final maxExtent = _scrollCtrl.position.maxScrollExtent;
              _scrollCtrl.jumpTo(savedOffset.clamp(0.0, maxExtent));
            }
          });
        }
      } else {
        final fetched = await repo.fetchTransactions(
          filter: _filter,
          page: _page,
          pageSize: _pageSize,
        );
        if (!mounted || reqId != _requestSeq) return;
        setState(() {
          _items.addAll(fetched);
          _page++;
          _hasMore = fetched.length == _pageSize;
        });
      }
    } catch (e) {
      if (mounted && reqId == _requestSeq) setState(() => _error = e.toString());
    } finally {
      if (mounted && reqId == _requestSeq) setState(() => _loading = false);
    }
  }

  Future<void> _openFilterSheet() async {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.read(accountsListProvider).asData?.value ?? [];
    final categories = ref.read(categoriesProvider).asData?.value ?? [];
    final projects = ref.read(projectsListProvider).asData?.value ?? [];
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
                          decoration: InputDecoration(labelText: l10n.isArabic ? 'السنة' : 'Year'),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(l10n.isArabic ? 'الكل' : 'All'),
                            ),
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
                          decoration: InputDecoration(labelText: l10n.isArabic ? 'الشهر' : 'Month'),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(l10n.isArabic ? 'الكل' : 'All'),
                            ),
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
                  DropdownButtonFormField<String?>(
                    initialValue: projects.any((p) => p.id == draft.projectId) ? draft.projectId : null,
                    decoration: InputDecoration(labelText: l10n.t('projects')),
                    items: [
                      DropdownMenuItem<String?>(value: null, child: Text(l10n.t('all_projects'))),
                      ...projects.map(
                        (p) => DropdownMenuItem(
                          value: p.id,
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: AppColors.parseHex(p.colorHex),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) => setSheetState(() {
                      draft = draft.copyWith(projectId: v, clearProject: v == null);
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<JournalEntryType?>(
                    initialValue: draft.entryType,
                    decoration: InputDecoration(labelText: l10n.t('all_types')),
                    items: [
                      DropdownMenuItem<JournalEntryType?>(value: null, child: Text(l10n.t('all_types'))),
                      ...JournalEntryType.values.map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(_localizedEntryType(l10n, t)),
                        ),
                      ),
                    ],
                    onChanged: (v) => setSheetState(() {
                      draft = draft.copyWith(entryType: v, clearType: v == null);
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: categories.any((c) => c.id == draft.categoryId) ? draft.categoryId : null,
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
                    decoration: InputDecoration(labelText: l10n.isArabic ? 'الترتيب' : 'Sort'),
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
                            _periodMode = _TransactionsPeriodMode.monthly;
                          } else {
                            _periodMode = _TransactionsPeriodMode.yearly;
                          }
                        } else if (_filter.startDate == null && _filter.endDate == null) {
                          _periodMode = _TransactionsPeriodMode.all;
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
    final isDark = theme.brightness == Brightness.dark;
    final projects = ref.watch(projectsListProvider).asData?.value ?? [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? [];

    // Automatically refresh paginated list & filtered totals in-place without losing scroll position
    ref.listen<int>(transactionsRevisionProvider, (prev, next) {
      if (prev != null && prev != next) {
        _load(reset: true, preserveScroll: true);
      }
    });

    // Apply incoming filter handoff (e.g., tapping "مصاريف أخرى" on the Home Spending by Project chart)
    ref.listen<TransactionFilter?>(pendingTransactionFilterProvider, (prev, next) {
      if (next != null) {
        _applyIncomingFilter(next);
        Future.microtask(() => ref.read(pendingTransactionFilterProvider.notifier).setFilter(null));
      }
    });

    final selectedProjectDropdownValue = _filter.withoutProjectOnly
        ? kUnassignedProjectFilterValue
        : (projects.any((p) => p.id == _filter.projectId) ? _filter.projectId : null);
    final selectedCategoryId = categories.any((c) => c.id == _filter.categoryId)
        ? _filter.categoryId
        : null;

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
                    final parts = <String>[periodText];
                    if (_filter.withoutProjectOnly) {
                      parts.add(l10n.isArabic ? 'بدون مشروع (مصاريف أخرى)' : 'Without Project');
                    } else if (selectedProjectDropdownValue != null) {
                      final proj =
                          projects.firstWhere((p) => p.id == selectedProjectDropdownValue);
                      parts.add(proj.name);
                    }
                    if (selectedCategoryId != null) {
                      final cat = categories.firstWhere((c) => c.id == selectedCategoryId);
                      parts.add(cat.localizedName(l10n.isArabic));
                    }
                    const ExportService()
                        .shareTransactionsPdf(
                          transactions: _items,
                          filterSummary: parts.join(' • '),
                          isArabic: l10n.isArabic,
                        )
                        .then((res) {
                      if (!context.mounted || !res.savedToDeviceDownloads) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 5),
                          content: Text(
                            l10n.isArabic
                                ? 'تم تنزيل التقرير في التنزيلات (Downloads/Mizan): ${res.fileName}'
                                : 'Downloaded to Downloads/Mizan: ${res.fileName}',
                          ),
                          action: res.savedUri != null
                              ? SnackBarAction(
                                  label: l10n.isArabic ? 'فتح' : 'Open',
                                  onPressed: () => const ExportService().openSavedFile(res),
                                )
                              : null,
                        ),
                      );
                    });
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
          // 1. Quick Monthly / Yearly / All-Time Period Switcher
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(
              children: [
                SegmentedButton<_TransactionsPeriodMode>(
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                    textStyle: WidgetStatePropertyAll(
                      theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  segments: [
                    ButtonSegment(
                      value: _TransactionsPeriodMode.monthly,
                      label: Text(l10n.t('period_monthly'), maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: _TransactionsPeriodMode.yearly,
                      label: Text(l10n.t('period_yearly'), maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment(
                      value: _TransactionsPeriodMode.all,
                      label: Text(l10n.t('period_all'), maxLines: 1, softWrap: false),
                    ),
                  ],
                  selected: {_periodMode},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => _setPeriodMode(s.first),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _periodMode == _TransactionsPeriodMode.all &&
                            _filter.startDate == null &&
                            _filter.endDate == null
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              l10n.t('all_time'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                onPressed: _previousPeriod,
                                icon: const Icon(Icons.chevron_left, size: 20),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 200),
                                    child: Text(
                                      _filter.startDate != null && _filter.endDate != null
                                          ? '${DateFormat.MMMd(l10n.locale.languageCode).format(_filter.startDate!)} - ${DateFormat.MMMd(l10n.locale.languageCode).format(_filter.endDate!)}'
                                          : (_periodMode == _TransactionsPeriodMode.monthly
                                              ? DateFormat.yMMMM(l10n.locale.languageCode)
                                                  .format(DateTime(_periodYear, _periodMonth))
                                              : '$_periodYear'),
                                      key: ValueKey(
                                        '${_periodMode.name}_${_periodYear}_${_periodMonth}_${_filter.startDate}_${_filter.endDate}',
                                      ),
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: _nextPeriod,
                                icon: const Icon(Icons.chevron_right, size: 20),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Live Filtered Summary Cards (Total Income & Total Expenses)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: _FilteredTotalCard(
                    label: l10n.t('total_income'),
                    money: _totals.totalIncome,
                    color: AppColors.income,
                    icon: Icons.south_west_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FilteredTotalCard(
                    label: l10n.t('total_expenses'),
                    money: _totals.totalExpenses,
                    color: AppColors.expense,
                    icon: Icons.north_east_rounded,
                  ),
                ),
              ],
            ),
          ),

          // 3. Inline Quick Filters: Project & Category
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    key: ValueKey('quick_proj_${selectedProjectDropdownValue ?? 'all'}_${projects.length}'),
                    initialValue: selectedProjectDropdownValue,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.t('projects'),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      prefixIcon: const Icon(Icons.architecture_outlined, size: 18),
                      prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          l10n.t('all_projects'),
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      DropdownMenuItem<String?>(
                        value: kUnassignedProjectFilterValue,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.folder_off_outlined,
                              size: 15,
                              color: Color(0xFF64748B),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                l10n.isArabic ? 'بدون مشروع (مصاريف أخرى)' : 'No Project (Other)',
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...projects.map(
                        (p) => DropdownMenuItem<String?>(
                          value: p.id,
                          child: Row(
                            children: [
                              Icon(
                                projectIconData(p.icon),
                                size: 15,
                                color: AppColors.parseHex(p.colorHex),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  p.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() {
                        if (v == null) {
                          _filter = _filter.copyWith(clearProject: true, clearType: true);
                        } else if (v == kUnassignedProjectFilterValue) {
                          _filter = _filter.copyWith(withoutProjectOnly: true);
                        } else {
                          _filter = _filter.copyWith(projectId: v, clearType: true);
                        }
                      });
                      _load(reset: true);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    key: ValueKey('quick_cat_${selectedCategoryId ?? 'all'}_${categories.length}'),
                    initialValue: selectedCategoryId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: l10n.t('category'),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      prefixIcon: const Icon(Icons.category_outlined, size: 18),
                      prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          l10n.t('all_categories'),
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      ...categories.map(
                        (c) => DropdownMenuItem<String?>(
                          value: c.id,
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: AppColors.parseHex(c.colorHex),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  c.localizedName(l10n.isArabic),
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() {
                        _filter = _filter.copyWith(categoryId: v, clearCategory: v == null);
                      });
                      _load(reset: true);
                    },
                  ),
                ),
              ],
            ),
          ),

          // 4. Search Input
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                hintText: l10n.t('search_transactions'),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _filter = _filter.copyWith(searchQuery: ''));
                          _load(reset: true);
                        },
                        icon: const Icon(Icons.clear, size: 18),
                      )
                    : null,
              ),
              onSubmitted: (value) {
                setState(() => _filter = _filter.copyWith(searchQuery: value));
                _load(reset: true);
              },
            ),
          ),

          // 5. Paginated Transaction List with Project Color Identity & Badges
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(reset: true, preserveScroll: true),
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
                          },
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 116),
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
                            final isCircleContrib =
                                t.entryType == JournalEntryType.circleContribution;
                            final isCirclePayout = t.entryType == JournalEntryType.circlePayout;
                            final isIncome = t.entryType == JournalEntryType.income ||
                                t.entryType == JournalEntryType.debtCollection ||
                                t.entryType == JournalEntryType.debtBorrowed;
                            final isTransfer = t.entryType == JournalEntryType.transfer;
                            final isNeutral = t.entryType == JournalEntryType.openingBalance ||
                                t.entryType == JournalEntryType.adjustment ||
                                t.entryType == JournalEntryType.reversal;
                            final color = isCircleContrib
                                ? const Color(0xFF0F766E)
                                : isCirclePayout
                                    ? const Color(0xFF0284C7)
                                    : isNeutral
                                        ? AppColors.primary
                                        : (isTransfer
                                            ? AppColors.transfer
                                            : (isIncome ? AppColors.income : AppColors.expense));
                            final icon = isCircleContrib
                                ? Icons.groups_rounded
                                : isCirclePayout
                                    ? Icons.savings_rounded
                                    : isNeutral
                                        ? Icons.tune_rounded
                                        : (isTransfer
                                            ? Icons.swap_horiz_rounded
                                            : (isIncome
                                                ? Icons.south_west_rounded
                                                : Icons.north_east_rounded));

                            final hasProject = t.projectId != null &&
                                t.projectName != null &&
                                t.projectName!.trim().isNotEmpty;
                            final projectColor = hasProject
                                ? AppColors.parseHex(t.projectColorHex ?? '#0284C7')
                                : null;

                            final cardContent = Row(
                              children: [
                                if (projectColor != null) ...[
                                  Container(
                                    width: 4,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      color: projectColor,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: (projectColor ?? color).withValues(alpha: 0.14),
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
                                      if (isCircleContrib || isCirclePayout) ...[
                                        const SizedBox(height: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: color.withValues(alpha: isDark ? 0.22 : 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: color.withValues(alpha: 0.42),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(icon, size: 13, color: color),
                                              const SizedBox(width: 5),
                                              Text(
                                                isCircleContrib
                                                    ? (l10n.isArabic
                                                        ? 'قسط جمعية'
                                                        : 'Circle Installment')
                                                    : (l10n.isArabic
                                                        ? 'قبض جمعية'
                                                        : 'Circle Payout'),
                                                style: theme.textTheme.labelSmall?.copyWith(
                                                  color: color,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      if (hasProject && projectColor != null) ...[
                                        const SizedBox(height: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: projectColor.withValues(
                                              alpha: isDark ? 0.22 : 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(
                                              color: projectColor.withValues(alpha: 0.45),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                projectIconData(t.projectIcon),
                                                size: 13,
                                                color: projectColor,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  t.projectName!,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.labelSmall?.copyWith(
                                                    color: isDark
                                                        ? Color.lerp(
                                                            projectColor,
                                                            Colors.white,
                                                            0.35,
                                                          )
                                                        : projectColor,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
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
                            );

                            return MizanFadeSlide(
                              delayMs: (index % 8) * 30,
                              offsetY: 8,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: projectColor != null
                                    ? Card(
                                        color: Color.alphaBlend(
                                          projectColor.withValues(alpha: isDark ? 0.13 : 0.06),
                                          isDark
                                              ? AppColors.darkSurface.withValues(alpha: 0.90)
                                              : AppColors.lightSurface.withValues(alpha: 0.95),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(20),
                                          side: BorderSide(
                                            color: projectColor.withValues(
                                              alpha: isDark ? 0.50 : 0.38,
                                            ),
                                            width: 1.2,
                                          ),
                                        ),
                                        child: InkWell(
                                          onTap: () async {
                                            await showModalBottomSheet<bool>(
                                              context: context,
                                              useRootNavigator: true,
                                              isScrollControlled: true,
                                              useSafeArea: true,
                                              builder: (_) => TransactionDetailSheet(transaction: t),
                                            );
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(12, 14, 14, 14),
                                            child: cardContent,
                                          ),
                                        ),
                                      )
                                    : MizanCard(
                                        onTap: () async {
                                          await showModalBottomSheet<bool>(
                                            context: context,
                                            useRootNavigator: true,
                                            isScrollControlled: true,
                                            useSafeArea: true,
                                            builder: (_) => TransactionDetailSheet(transaction: t),
                                          );
                                        },
                                        child: cardContent,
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

String _localizedEntryType(AppLocalizations l10n, JournalEntryType type) {
  if (!l10n.isArabic) {
    return switch (type) {
      JournalEntryType.income => 'Income',
      JournalEntryType.expense => 'Expense',
      JournalEntryType.transfer => 'Transfer',
      JournalEntryType.adjustment => 'Adjustment',
      JournalEntryType.openingBalance => 'Opening Balance',
      JournalEntryType.debtLent => 'Debt Lent',
      JournalEntryType.debtBorrowed => 'Loan Received',
      JournalEntryType.debtRepayment => 'Debt Repayment',
      JournalEntryType.debtCollection => 'Debt Collection',
      JournalEntryType.circleContribution => 'Circle Installment',
      JournalEntryType.circlePayout => 'Circle Payout',
      JournalEntryType.reversal => 'Reversal',
    };
  }
  return switch (type) {
    JournalEntryType.income => 'دخل',
    JournalEntryType.expense => 'مصروف',
    JournalEntryType.transfer => 'تحويل',
    JournalEntryType.adjustment => 'تسوية رصيد',
    JournalEntryType.openingBalance => 'رصيد افتتاحي',
    JournalEntryType.debtLent => 'إقراض',
    JournalEntryType.debtBorrowed => 'قرض مُستلَم',
    JournalEntryType.debtRepayment => 'سداد دين',
    JournalEntryType.debtCollection => 'تحصيل دين',
    JournalEntryType.circleContribution => 'قسط جمعية',
    JournalEntryType.circlePayout => 'قبض جمعية',
    JournalEntryType.reversal => 'عكس قيد',
  };
}

class _FilteredTotalCard extends StatelessWidget {
  const _FilteredTotalCard({
    required this.label,
    required this.money,
    required this.color,
    required this.icon,
  });

  final String label;
  final Money money;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          color.withValues(alpha: isDark ? 0.14 : 0.08),
          isDark
              ? AppColors.darkSurface.withValues(alpha: 0.88)
              : AppColors.lightSurface.withValues(alpha: 0.94),
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.35 : 0.25),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                AmountText(
                  money: money,
                  color: color,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
