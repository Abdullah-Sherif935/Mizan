import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';
import '../../accounts/domain/account_model.dart';
import '../../categories/data/categories_repository.dart';
import '../../circles/data/circles_repository.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../debts/data/debts_repository.dart';
import '../../projects/data/projects_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../domain/sync_operation.dart';

/// Pure, decimal-exact (`Money`) optimistic overlay that projects queued offline
/// [SyncOperation]s onto cached accounts, dashboard summaries, projects, debts,
/// and transaction lists so offline edits appear immediately in the UI without
/// mutating or duplicating canonical server records.
class OfflineOverlay {
  const OfflineOverlay._();

  static const List<SyncOpStatus> activePendingStatuses = [
    SyncOpStatus.pending,
    SyncOpStatus.failed,
    SyncOpStatus.syncing,
  ];

  static String? _str(Map<String, dynamic> p, String key) {
    final v = p[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  static DateTime _parseDate(Map<String, dynamic> p, String key, DateTime fallback) {
    final raw = _str(p, key);
    if (raw == null) return fallback;
    return DateTime.tryParse(raw) ?? fallback;
  }

  static Money _money(Map<String, dynamic> p, String key, String currency) {
    return Money.fromDynamic(p[key] ?? 0, currencyCode: currency);
  }

  static Money _neg(Money m) => Money.zero(currencyCode: m.currencyCode) - m;

  static List<Map<String, dynamic>> _allocations(Map<String, dynamic> p) {
    final raw = p['p_allocations'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  /// Applies pending offline operations to account balances.
  static List<FinancialAccount> applyToAccounts(
    List<FinancialAccount> baseAccounts,
    List<SyncOperation> pendingOps, {
    List<DebtRecord> baseDebts = const [],
  }) {
    if (pendingOps.isEmpty || baseAccounts.isEmpty) return baseAccounts;

    final deltas = <String, Money>{};
    final currencies = {for (final a in baseAccounts) a.id: a.currencyCode};
    final debtDirections = {for (final d in baseDebts) d.id: d.direction};

    void addDelta(String? accountId, Money delta) {
      if (accountId == null) return;
      final cur = currencies[accountId];
      if (cur == null || cur != delta.currencyCode) return;
      final existing = deltas[accountId] ?? Money.zero(currencyCode: cur);
      deltas[accountId] = existing + delta;
    }

    for (final op in pendingOps) {
      final p = op.payload;
      switch (op.type) {
        case SyncOpType.postIncome:
          final accId = _str(p, 'p_account_id');
          final cur = currencies[accId];
          if (cur != null) {
            addDelta(accId, _money(p, 'p_amount', cur));
          }
        case SyncOpType.postExpense:
          final accId = _str(p, 'p_account_id');
          final cur = currencies[accId];
          if (cur != null) {
            addDelta(accId, _neg(_money(p, 'p_amount', cur)));
          }
        case SyncOpType.postTransfer:
          final fromId = _str(p, 'p_source_account_id') ?? _str(p, 'p_from_account_id');
          final toId = _str(p, 'p_destination_account_id') ?? _str(p, 'p_to_account_id');
          final fromCur = currencies[fromId];
          final toCur = currencies[toId];
          if (fromCur != null) {
            final amt = _money(p, 'p_amount', fromCur);
            final fee = _money(p, 'p_fee_amount', fromCur);
            addDelta(fromId, _neg(amt + fee));
          }
          if (toCur != null) {
            final amt = _money(p, 'p_amount', toCur);
            addDelta(toId, amt);
          }
        case SyncOpType.postAdjustment:
          final accId = _str(p, 'p_account_id');
          final cur = currencies[accId];
          if (cur != null) {
            final amt = _money(p, 'p_amount', cur);
            final dir = _str(p, 'p_direction');
            addDelta(accId, dir == 'decrease' ? _neg(amt) : amt);
          }
        case SyncOpType.editJournalEntry:
        case SyncOpType.reverseJournalEntry:
          // 1. Reverse the original transaction's balance effect
          final origType = _str(p, '_orig_entry_type');
          final origAcc = _str(p, '_orig_account_id');
          final origCounter = _str(p, '_orig_counterparty_account_id');
          final origCur = currencies[origAcc];
          if (origType != null && origAcc != null && origCur != null) {
            final origAmt = _money(p, '_orig_amount', origCur);
            final origFee = _money(p, '_orig_fee_amount', origCur);
            if (origType == 'income') {
              addDelta(origAcc, _neg(origAmt));
            } else if (origType == 'expense') {
              addDelta(origAcc, origAmt);
            } else if (origType == 'transfer') {
              addDelta(origAcc, origAmt + origFee);
              if (origCounter != null && currencies[origCounter] == origCur) {
                addDelta(origCounter, _neg(origAmt));
              }
            } else if (origType == 'circle_contribution') {
              addDelta(origAcc, origAmt);
            } else if (origType == 'circle_payout') {
              addDelta(origAcc, _neg(origAmt));
            }
          }
          // 2. For editJournalEntry, apply the replacement transaction's balance effect
          if (op.type == SyncOpType.editJournalEntry) {
            final newType = _str(p, 'p_entry_type');
            final newAcc = _str(p, 'p_account_id');
            final newCounter = _str(p, 'p_counterparty_account_id');
            final newCur = currencies[newAcc];
            if (newType != null && newAcc != null && newCur != null) {
              final newAmt = _money(p, 'p_amount', newCur);
              final newFee = _money(p, 'p_fee_amount', newCur);
              if (newType == 'income') {
                addDelta(newAcc, newAmt);
              } else if (newType == 'expense') {
                addDelta(newAcc, _neg(newAmt));
              } else if (newType == 'transfer') {
                addDelta(newAcc, _neg(newAmt + newFee));
                if (newCounter != null && currencies[newCounter] == newCur) {
                  addDelta(newCounter, newAmt);
                }
              } else if (newType == 'adjustment') {
                final dir = _str(p, 'p_adjustment_direction');
                addDelta(newAcc, dir == 'decrease' ? _neg(newAmt) : newAmt);
              }
            }
          }
        case SyncOpType.createDebt:
          final accId = _str(p, 'p_account_id');
          final cur = _str(p, 'p_currency_code') ?? currencies[accId];
          final dir = _str(p, 'p_direction');
          if (accId != null && cur != null) {
            final amt = _money(p, 'p_amount', cur);
            addDelta(accId, dir == 'i_owe' ? amt : _neg(amt));
          }
        case SyncOpType.createMultiAccountLoan:
          final cur = _str(p, 'p_currency_code') ?? 'EGP';
          for (final alloc in _allocations(p)) {
            final accId = _str(alloc, 'account_id');
            if (accId != null) {
              addDelta(accId, Money.fromDynamic(alloc['amount'], currencyCode: cur));
            }
          }
        case SyncOpType.addToDebt:
          final debtId = _str(p, 'p_debt_id');
          final dir = debtDirections[debtId] ?? DebtDirection.iOwe;
          for (final alloc in _allocations(p)) {
            final accId = _str(alloc, 'account_id');
            final cur = currencies[accId];
            if (accId != null && cur != null) {
              final amt = Money.fromDynamic(alloc['amount'], currencyCode: cur);
              addDelta(accId, dir == DebtDirection.iOwe ? amt : _neg(amt));
            }
          }
        case SyncOpType.recordDebtPayment:
          final debtId = _str(p, 'p_debt_id');
          final accId = _str(p, 'p_account_id');
          final cur = currencies[accId];
          final dir = debtDirections[debtId] ?? DebtDirection.iOwe;
          if (accId != null && cur != null) {
            final amt = _money(p, 'p_amount', cur);
            // Paying a debt I owe decreases my account; collecting owed_to_me increases my account
            addDelta(accId, dir == DebtDirection.iOwe ? _neg(amt) : amt);
          }
        case SyncOpType.recordSplitDebtPayment:
          final debtId = _str(p, 'p_debt_id');
          final dir = debtDirections[debtId] ?? DebtDirection.iOwe;
          for (final alloc in _allocations(p)) {
            final accId = _str(alloc, 'account_id');
            final cur = currencies[accId];
            if (accId != null && cur != null) {
              final amt = Money.fromDynamic(alloc['amount'], currencyCode: cur);
              addDelta(accId, dir == DebtDirection.iOwe ? _neg(amt) : amt);
            }
          }
        case SyncOpType.payCircleContribution:
          final accId = _str(p, 'p_account_id');
          final cur = currencies[accId];
          if (accId != null && cur != null) {
            addDelta(accId, _neg(_money(p, 'p_amount', cur)));
          }
        case SyncOpType.receiveCirclePayout:
          for (final alloc in _allocations(p)) {
            final accId = _str(alloc, 'account_id');
            final cur = currencies[accId];
            if (accId != null && cur != null) {
              addDelta(accId, Money.fromDynamic(alloc['amount'], currencyCode: cur));
            }
          }
        case SyncOpType.createFinancialAccount:
        case SyncOpType.createSavingsCircle:
        case SyncOpType.updateSavingsCircle:
        case SyncOpType.tableInsert:
        case SyncOpType.tableUpdate:
        case SyncOpType.tableDelete:
          break;
      }
    }

    if (deltas.isEmpty) return baseAccounts;

    return baseAccounts.map((a) {
      final delta = deltas[a.id];
      if (delta == null || delta.isZero) return a;
      final newBal = a.balance + delta;
      return FinancialAccount(
        id: a.id,
        userId: a.userId,
        ledgerAccountId: a.ledgerAccountId,
        name: a.name,
        type: a.type,
        currencyCode: a.currencyCode,
        isLiability: a.isLiability,
        openingBalance: a.openingBalance,
        balance: newBal,
        amountOwed: newBal.isNegative ? newBal.abs() : Money.zero(currencyCode: a.currencyCode),
        isArchived: a.isArchived,
        includeInNetWorth: a.includeInNetWorth,
        icon: a.icon,
        colorHex: a.colorHex,
        sortOrder: a.sortOrder,
        creditLimit: a.creditLimit,
        institutionName: a.institutionName,
        notes: a.notes,
        createdAt: a.createdAt,
      );
    }).toList();
  }

  /// Applies pending offline debt operations onto cached debt records.
  static List<DebtRecord> applyToDebts(
    List<DebtRecord> baseDebts,
    List<SyncOperation> pendingOps,
  ) {
    if (pendingOps.isEmpty) return baseDebts;
    final list = List<DebtRecord>.from(baseDebts);

    for (final op in pendingOps) {
      final p = op.payload;
      switch (op.type) {
        case SyncOpType.createDebt:
          final cur = _str(p, 'p_currency_code') ?? 'EGP';
          final amt = _money(p, 'p_amount', cur);
          list.insert(
            0,
            DebtRecord(
              id: 'offline_${op.id}',
              userId: op.userId,
              direction: DebtDirection.fromDb(_str(p, 'p_direction') ?? 'i_owe'),
              counterpartyName: _str(p, 'p_counterparty_name') ?? '',
              originalAmount: amt,
              remainingAmount: amt,
              currencyCode: cur,
              status: DebtStatus.open,
              accountId: _str(p, 'p_account_id'),
              dueDate: _str(p, 'p_due_date') != null ? DateTime.tryParse(_str(p, 'p_due_date')!) : null,
              notes: _str(p, 'p_notes'),
              createdAt: op.createdAt,
            ),
          );
        case SyncOpType.createMultiAccountLoan:
          final cur = _str(p, 'p_currency_code') ?? 'EGP';
          final amt = _money(p, 'p_total_amount', cur);
          list.insert(
            0,
            DebtRecord(
              id: 'offline_${op.id}',
              userId: op.userId,
              direction: DebtDirection.iOwe,
              counterpartyName: _str(p, 'p_lender_name') ?? '',
              originalAmount: amt,
              remainingAmount: amt,
              currencyCode: cur,
              status: DebtStatus.open,
              dueDate: _str(p, 'p_due_date') != null ? DateTime.tryParse(_str(p, 'p_due_date')!) : null,
              notes: _str(p, 'p_description'),
              createdAt: op.createdAt,
            ),
          );
        case SyncOpType.addToDebt:
          final debtId = _str(p, 'p_debt_id');
          final idx = list.indexWhere((d) => d.id == debtId);
          if (idx >= 0) {
            final d = list[idx];
            var added = Money.zero(currencyCode: d.currencyCode);
            for (final alloc in _allocations(p)) {
              added = added + Money.fromDynamic(alloc['amount'], currencyCode: d.currencyCode);
            }
            final newOrig = d.originalAmount + added;
            final newRem = d.remainingAmount + added;
            list[idx] = DebtRecord(
              id: d.id,
              userId: d.userId,
              direction: d.direction,
              counterpartyName: d.counterpartyName,
              originalAmount: newOrig,
              remainingAmount: newRem,
              currencyCode: d.currencyCode,
              status: newRem == newOrig ? DebtStatus.open : DebtStatus.partiallyPaid,
              accountId: d.accountId,
              dueDate: d.dueDate,
              notes: d.notes,
              createdAt: d.createdAt,
            );
          }
        case SyncOpType.recordDebtPayment:
          final debtId = _str(p, 'p_debt_id');
          final idx = list.indexWhere((d) => d.id == debtId);
          if (idx >= 0) {
            final d = list[idx];
            final paid = _money(p, 'p_amount', d.currencyCode);
            final newRem = d.remainingAmount - paid;
            final clamped = newRem.isNegative ? Money.zero(currencyCode: d.currencyCode) : newRem;
            list[idx] = DebtRecord(
              id: d.id,
              userId: d.userId,
              direction: d.direction,
              counterpartyName: d.counterpartyName,
              originalAmount: d.originalAmount,
              remainingAmount: clamped,
              currencyCode: d.currencyCode,
              status: clamped.isZero ? DebtStatus.settled : DebtStatus.partiallyPaid,
              accountId: d.accountId,
              dueDate: d.dueDate,
              notes: d.notes,
              createdAt: d.createdAt,
            );
          }
        case SyncOpType.recordSplitDebtPayment:
          final debtId = _str(p, 'p_debt_id');
          final idx = list.indexWhere((d) => d.id == debtId);
          if (idx >= 0) {
            final d = list[idx];
            var paid = Money.zero(currencyCode: d.currencyCode);
            for (final alloc in _allocations(p)) {
              paid = paid + Money.fromDynamic(alloc['amount'], currencyCode: d.currencyCode);
            }
            final newRem = d.remainingAmount - paid;
            final clamped = newRem.isNegative ? Money.zero(currencyCode: d.currencyCode) : newRem;
            list[idx] = DebtRecord(
              id: d.id,
              userId: d.userId,
              direction: d.direction,
              counterpartyName: d.counterpartyName,
              originalAmount: d.originalAmount,
              remainingAmount: clamped,
              currencyCode: d.currencyCode,
              status: clamped.isZero ? DebtStatus.settled : DebtStatus.partiallyPaid,
              accountId: d.accountId,
              dueDate: d.dueDate,
              notes: d.notes,
              createdAt: d.createdAt,
            );
          }
        default:
          break;
      }
    }

    return list;
  }

  /// Applies pending offline Savings Circle (Gam'eya) payments and payouts onto cached circles.
  static List<SavingsCircleSummary> applyToCircles(
    List<SavingsCircleSummary> baseCircles,
    List<SyncOperation> pendingOps, {
    List<FinancialAccount> accounts = const [],
  }) {
    if (pendingOps.isEmpty || baseCircles.isEmpty) return baseCircles;
    final hasCircleOps = pendingOps.any((o) =>
        o.type == SyncOpType.payCircleContribution ||
        o.type == SyncOpType.receiveCirclePayout ||
        o.type == SyncOpType.reverseJournalEntry);
    if (!hasCircleOps) return baseCircles;

    final accMap = {for (final a in accounts) a.id: a.name};
    final list = List<SavingsCircleSummary>.from(baseCircles);

    for (final op in pendingOps) {
      final p = op.payload;
      if (op.type == SyncOpType.payCircleContribution) {
        final circleId = _str(p, 'p_circle_id');
        final idx = list.indexWhere((c) => c.id == circleId);
        if (idx < 0) continue;
        final c = list[idx];
        final amt = _money(p, 'p_amount', c.currencyCode);
        final accId = _str(p, 'p_account_id') ?? '';
        final monthNum = (p['p_month_number'] as num?)?.toInt() ?? c.nextUnpaidMonth;
        final entryDate = _parseDate(p, 'p_entry_date', op.createdAt);
        final newPaid = c.totalPaid + amt;
        final newNet = newPaid - c.totalReceived;
        final newContribs = [
          CircleContributionRecord(
            id: 'offline_${op.id}',
            monthNumber: monthNum,
            accountId: accId,
            accountName: accMap[accId],
            amount: amt,
            paidAt: entryDate,
            notes: _str(p, 'p_notes'),
          ),
          ...c.contributions,
        ];
        final allPayoutsDone = c.payouts.isEmpty || c.payouts.every((pt) => pt.isReceived);
        final isCompleted = (c.paidCount + 1) >= c.totalMonths && allPayoutsDone && newNet.isZero;
        list[idx] = SavingsCircleSummary(
          id: c.id,
          name: c.name,
          organizerName: c.organizerName,
          currencyCode: c.currencyCode,
          monthlyAmount: c.monthlyAmount,
          totalMonths: c.totalMonths,
          startDate: c.startDate,
          paymentDay: c.paymentDay,
          reminderDaysBefore: c.reminderDaysBefore,
          status: isCompleted ? SavingsCircleStatus.completed : c.status,
          colorHex: c.colorHex,
          notes: c.notes,
          ledgerAccountId: c.ledgerAccountId,
          totalPaid: newPaid,
          paidCount: c.paidCount + 1,
          totalReceived: c.totalReceived,
          totalExpectedPayout: c.totalExpectedPayout,
          netPosition: newNet,
          payouts: c.payouts,
          contributions: newContribs,
          createdAt: c.createdAt,
        );
      } else if (op.type == SyncOpType.receiveCirclePayout) {
        final circleId = _str(p, 'p_circle_id');
        final payoutId = _str(p, 'p_payout_id');
        final idx = list.indexWhere((c) => c.id == circleId);
        if (idx < 0) continue;
        final c = list[idx];
        var received = Money.zero(currencyCode: c.currencyCode);
        for (final alloc in _allocations(p)) {
          received = received + Money.fromDynamic(alloc['amount'], currencyCode: c.currencyCode);
        }
        final entryDate = _parseDate(p, 'p_entry_date', op.createdAt);
        final newRec = c.totalReceived + received;
        final newNet = c.totalPaid - newRec;
        final updatedPayouts = c.payouts.map((pt) {
          if (pt.id != payoutId) return pt;
          return CirclePayoutTurn(
            id: pt.id,
            monthNumber: pt.monthNumber,
            expectedAmount: pt.expectedAmount,
            receivedAmount: received,
            isReceived: true,
            receivedAt: entryDate,
            notes: _str(p, 'p_notes') ?? pt.notes,
          );
        }).toList();
        final allPayoutsDone = updatedPayouts.every((pt) => pt.isReceived);
        final isCompleted = c.paidCount >= c.totalMonths && allPayoutsDone && newNet.isZero;
        list[idx] = SavingsCircleSummary(
          id: c.id,
          name: c.name,
          organizerName: c.organizerName,
          currencyCode: c.currencyCode,
          monthlyAmount: c.monthlyAmount,
          totalMonths: c.totalMonths,
          startDate: c.startDate,
          paymentDay: c.paymentDay,
          reminderDaysBefore: c.reminderDaysBefore,
          status: isCompleted ? SavingsCircleStatus.completed : c.status,
          colorHex: c.colorHex,
          notes: c.notes,
          ledgerAccountId: c.ledgerAccountId,
          totalPaid: c.totalPaid,
          paidCount: c.paidCount,
          totalReceived: newRec,
          totalExpectedPayout: c.totalExpectedPayout,
          netPosition: newNet,
          payouts: updatedPayouts,
          contributions: c.contributions,
          createdAt: c.createdAt,
        );
      } else if (op.type == SyncOpType.reverseJournalEntry) {
        final reversedId = _str(p, 'p_entry_id');
        if (reversedId == null) continue;
        for (int i = 0; i < list.length; i++) {
          final c = list[i];
          final matchedContrib = c.contributions.where((x) => x.journalEntryId == reversedId).toList();
          if (matchedContrib.isNotEmpty) {
            final removedAmt = matchedContrib.fold(
              Money.zero(currencyCode: c.currencyCode),
              (acc, x) => acc + x.amount,
            );
            final remainingContribs =
                c.contributions.where((x) => x.journalEntryId != reversedId).toList();
            final newPaid = c.totalPaid - removedAmt;
            list[i] = SavingsCircleSummary(
              id: c.id,
              name: c.name,
              organizerName: c.organizerName,
              currencyCode: c.currencyCode,
              monthlyAmount: c.monthlyAmount,
              totalMonths: c.totalMonths,
              startDate: c.startDate,
              paymentDay: c.paymentDay,
              reminderDaysBefore: c.reminderDaysBefore,
              status: c.status == SavingsCircleStatus.completed
                  ? SavingsCircleStatus.active
                  : c.status,
              colorHex: c.colorHex,
              notes: c.notes,
              ledgerAccountId: c.ledgerAccountId,
              totalPaid: newPaid,
              paidCount: remainingContribs.length,
              totalReceived: c.totalReceived,
              totalExpectedPayout: c.totalExpectedPayout,
              netPosition: newPaid - c.totalReceived,
              payouts: c.payouts,
              contributions: remainingContribs,
              createdAt: c.createdAt,
            );
            break;
          }
          final matchedPayout = c.payouts.where((x) => x.journalEntryId == reversedId).toList();
          if (matchedPayout.isNotEmpty) {
            final removedRec = matchedPayout.fold(
              Money.zero(currencyCode: c.currencyCode),
              (acc, x) => acc + x.receivedAmount,
            );
            final updatedPayouts = c.payouts.map((pt) {
              if (pt.journalEntryId != reversedId) return pt;
              return CirclePayoutTurn(
                id: pt.id,
                monthNumber: pt.monthNumber,
                expectedAmount: pt.expectedAmount,
                receivedAmount: Money.zero(currencyCode: c.currencyCode),
                isReceived: false,
                notes: pt.notes,
              );
            }).toList();
            final newRec = c.totalReceived - removedRec;
            list[i] = SavingsCircleSummary(
              id: c.id,
              name: c.name,
              organizerName: c.organizerName,
              currencyCode: c.currencyCode,
              monthlyAmount: c.monthlyAmount,
              totalMonths: c.totalMonths,
              startDate: c.startDate,
              paymentDay: c.paymentDay,
              reminderDaysBefore: c.reminderDaysBefore,
              status: c.status == SavingsCircleStatus.completed
                  ? SavingsCircleStatus.active
                  : c.status,
              colorHex: c.colorHex,
              notes: c.notes,
              ledgerAccountId: c.ledgerAccountId,
              totalPaid: c.totalPaid,
              paidCount: c.paidCount,
              totalReceived: newRec,
              totalExpectedPayout: c.totalExpectedPayout,
              netPosition: c.totalPaid - newRec,
              payouts: updatedPayouts,
              contributions: c.contributions,
              createdAt: c.createdAt,
            );
            break;
          }
        }
      }
    }
    return list;
  }

  /// Applies pending offline operations to the Dashboard summary (Net Worth, Assets, Liabilities,
  /// Period Income, Period Expenses, and Net Cash Flow).
  static DashboardSummary applyToDashboardSummary({
    required DashboardSummary base,
    required DashboardPeriod period,
    required List<SyncOperation> pendingOps,
    required List<FinancialAccount> baseAccounts,
    required List<DebtRecord> baseDebts,
    List<SavingsCircleSummary> baseCircles = const [],
  }) {
    if (pendingOps.isEmpty) return base;
    final cur = base.currencyCode;

    final updatedAccounts = applyToAccounts(baseAccounts, pendingOps, baseDebts: baseDebts);
    final updatedDebts = applyToDebts(baseDebts, pendingOps);
    final updatedCircles = applyToCircles(baseCircles, pendingOps, accounts: baseAccounts);

    Money accountAssets = base.accountAssets;
    Money accountLiabilities = base.accountLiabilities;
    if (updatedAccounts.isNotEmpty) {
      accountAssets = Money.zero(currencyCode: cur);
      accountLiabilities = Money.zero(currencyCode: cur);
      for (final a in updatedAccounts) {
        if (a.isArchived || !a.includeInNetWorth || a.currencyCode != cur) continue;
        if (a.balance.isPositive) {
          accountAssets = accountAssets + a.balance;
        } else if (a.balance.isNegative) {
          accountLiabilities = accountLiabilities + a.balance.abs();
        }
      }
    }

    Money owedToMe = base.moneyOwedToMe;
    Money iOwe = base.moneyIOwe;
    final hasDebtOrCircleChanges = updatedDebts.isNotEmpty ||
        updatedCircles.isNotEmpty ||
        pendingOps.any((o) =>
            o.type == SyncOpType.createDebt ||
            o.type == SyncOpType.createMultiAccountLoan ||
            o.type == SyncOpType.addToDebt ||
            o.type == SyncOpType.recordDebtPayment ||
            o.type == SyncOpType.recordSplitDebtPayment ||
            o.type == SyncOpType.payCircleContribution ||
            o.type == SyncOpType.receiveCirclePayout);
    if (hasDebtOrCircleChanges) {
      owedToMe = Money.zero(currencyCode: cur);
      iOwe = Money.zero(currencyCode: cur);
      for (final d in updatedDebts) {
        if (d.currencyCode != cur) continue;
        if (d.status != DebtStatus.open && d.status != DebtStatus.partiallyPaid) continue;
        if (d.direction == DebtDirection.owedToMe) {
          owedToMe = owedToMe + d.remainingAmount;
        } else {
          iOwe = iOwe + d.remainingAmount;
        }
      }
      for (final c in updatedCircles) {
        if (c.currencyCode != cur || c.status == SavingsCircleStatus.cancelled) continue;
        if (c.netPosition.isPositive) {
          owedToMe = owedToMe + c.netPosition;
        } else if (c.netPosition.isNegative) {
          iOwe = iOwe + c.netPosition.abs();
        }
      }
    }

    final accCurrencies = {for (final a in baseAccounts) a.id: a.currencyCode};
    var periodIncome = base.periodIncome;
    var periodExpenses = base.periodExpenses;

    for (final op in pendingOps) {
      final p = op.payload;
      final date = _parseDate(p, 'p_entry_date', op.createdAt);
      if (date.isBefore(period.startUtc) || !date.isBefore(period.endUtc)) {
        continue;
      }
      if (op.type == SyncOpType.postIncome) {
        final accCur = accCurrencies[_str(p, 'p_account_id')] ?? cur;
        if (accCur == cur) {
          periodIncome = periodIncome + _money(p, 'p_amount', cur);
        }
      } else if (op.type == SyncOpType.postExpense) {
        final accCur = accCurrencies[_str(p, 'p_account_id')] ?? cur;
        if (accCur == cur) {
          periodExpenses = periodExpenses + _money(p, 'p_amount', cur);
        }
      } else if (op.type == SyncOpType.postTransfer) {
        final fromId = _str(p, 'p_source_account_id') ?? _str(p, 'p_from_account_id');
        final accCur = accCurrencies[fromId] ?? cur;
        if (accCur == cur) {
          periodExpenses = periodExpenses + _money(p, 'p_fee_amount', cur);
        }
      } else if (op.type == SyncOpType.editJournalEntry ||
          op.type == SyncOpType.reverseJournalEntry) {
        // Subtract original if its date fell inside [period]
        final origDate = _parseDate(p, '_orig_entry_date', op.createdAt);
        final origCur = _str(p, '_orig_currency_code') ??
            accCurrencies[_str(p, '_orig_account_id')] ??
            cur;
        if (origCur == cur &&
            !origDate.isBefore(period.startUtc) &&
            origDate.isBefore(period.endUtc)) {
          final origType = _str(p, '_orig_entry_type');
          if (origType == 'income') {
            periodIncome = periodIncome - _money(p, '_orig_amount', cur);
          } else if (origType == 'expense') {
            periodExpenses = periodExpenses - _money(p, '_orig_amount', cur);
          } else if (origType == 'transfer') {
            periodExpenses = periodExpenses - _money(p, '_orig_fee_amount', cur);
          }
        }
        // Add replacement if editJournalEntry and its date falls inside [period]
        if (op.type == SyncOpType.editJournalEntry) {
          final newCur = accCurrencies[_str(p, 'p_account_id')] ?? origCur;
          if (newCur == cur &&
              !date.isBefore(period.startUtc) &&
              date.isBefore(period.endUtc)) {
            final newType = _str(p, 'p_entry_type');
            if (newType == 'income') {
              periodIncome = periodIncome + _money(p, 'p_amount', cur);
            } else if (newType == 'expense') {
              periodExpenses = periodExpenses + _money(p, 'p_amount', cur);
            } else if (newType == 'transfer') {
              periodExpenses = periodExpenses + _money(p, 'p_fee_amount', cur);
            }
          }
        }
      }
    }

    final totalAssets = accountAssets + owedToMe;
    final totalLiabilities = accountLiabilities + iOwe;

    return DashboardSummary(
      currencyCode: cur,
      accountAssets: accountAssets,
      accountLiabilities: accountLiabilities,
      moneyOwedToMe: owedToMe,
      moneyIOwe: iOwe,
      totalAssets: totalAssets,
      totalLiabilities: totalLiabilities,
      netWorth: totalAssets - totalLiabilities,
      periodIncome: periodIncome,
      periodExpenses: periodExpenses,
      netCashFlow: periodIncome - periodExpenses,
    );
  }

  /// Applies pending offline expense/income ops to cached Project summaries.
  static List<ProjectSummary> applyToProjects(
    List<ProjectSummary> baseProjects,
    List<SyncOperation> pendingOps,
  ) {
    if (pendingOps.isEmpty || baseProjects.isEmpty) return baseProjects;
    final expDeltas = <String, Money>{};
    final expCounts = <String, int>{};
    final incDeltas = <String, Money>{};
    final incCounts = <String, int>{};
    final projCur = {for (final p in baseProjects) p.id: p.currencyCode};

    for (final op in pendingOps) {
      if (op.type == SyncOpType.postExpense || op.type == SyncOpType.postIncome) {
        final projId = _str(op.payload, 'p_project_id');
        if (projId == null || !projCur.containsKey(projId)) continue;
        final cur = projCur[projId]!;
        final amt = _money(op.payload, 'p_amount', cur);
        if (op.type == SyncOpType.postExpense) {
          expDeltas[projId] = (expDeltas[projId] ?? Money.zero(currencyCode: cur)) + amt;
          expCounts[projId] = (expCounts[projId] ?? 0) + 1;
        } else {
          incDeltas[projId] = (incDeltas[projId] ?? Money.zero(currencyCode: cur)) + amt;
          incCounts[projId] = (incCounts[projId] ?? 0) + 1;
        }
      } else if (op.type == SyncOpType.editJournalEntry ||
          op.type == SyncOpType.reverseJournalEntry) {
        final p = op.payload;
        final origProj = _str(p, '_orig_project_id');
        final origType = _str(p, '_orig_entry_type');
        if (origProj != null && projCur.containsKey(origProj)) {
          final cur = projCur[origProj]!;
          final origAmt = _money(p, '_orig_amount', cur);
          if (origType == 'expense') {
            expDeltas[origProj] = (expDeltas[origProj] ?? Money.zero(currencyCode: cur)) - origAmt;
            expCounts[origProj] = (expCounts[origProj] ?? 0) - 1;
          } else if (origType == 'income') {
            incDeltas[origProj] = (incDeltas[origProj] ?? Money.zero(currencyCode: cur)) - origAmt;
            incCounts[origProj] = (incCounts[origProj] ?? 0) - 1;
          }
        }
        if (op.type == SyncOpType.editJournalEntry) {
          final newProj = _str(p, 'p_project_id');
          final newType = _str(p, 'p_entry_type');
          if (newProj != null && projCur.containsKey(newProj)) {
            final cur = projCur[newProj]!;
            final newAmt = _money(p, 'p_amount', cur);
            if (newType == 'expense') {
              expDeltas[newProj] = (expDeltas[newProj] ?? Money.zero(currencyCode: cur)) + newAmt;
              expCounts[newProj] = (expCounts[newProj] ?? 0) + 1;
            } else if (newType == 'income') {
              incDeltas[newProj] = (incDeltas[newProj] ?? Money.zero(currencyCode: cur)) + newAmt;
              incCounts[newProj] = (incCounts[newProj] ?? 0) + 1;
            }
          }
        }
      }
    }

    if (expDeltas.isEmpty && incDeltas.isEmpty) return baseProjects;

    return baseProjects.map((p) {
      final dExp = expDeltas[p.id];
      final dInc = incDeltas[p.id];
      if (dExp == null && dInc == null) return p;
      final newSpent = p.totalSpent + (dExp ?? Money.zero(currencyCode: p.currencyCode));
      final newInc = p.totalIncome + (dInc ?? Money.zero(currencyCode: p.currencyCode));
      final newExpCount = (p.expenseCount + (expCounts[p.id] ?? 0)).clamp(0, 1 << 30);
      final newIncCount = (p.incomeCount + (incCounts[p.id] ?? 0)).clamp(0, 1 << 30);
      return ProjectSummary(
        id: p.id,
        name: p.name,
        description: p.description,
        currencyCode: p.currencyCode,
        budgetAmount: p.budgetAmount,
        status: p.status,
        trackingMode: p.trackingMode,
        colorHex: p.colorHex,
        icon: p.icon,
        startDate: p.startDate,
        targetEndDate: p.targetEndDate,
        totalSpent: newSpent,
        expenseCount: newExpCount,
        totalIncome: newInc,
        incomeCount: newIncCount,
        netProfit: newInc - newSpent,
        remainingBudget: p.budgetAmount != null ? (p.budgetAmount! - newSpent) : null,
        createdAt: p.createdAt,
      );
    }).toList();
  }

  /// Applies pending offline expenses onto Spending by Category slices.
  static List<CategorySpendingSlice> applyToSpendingByCategory({
    required List<CategorySpendingSlice> baseSlices,
    required String currencyCode,
    required DashboardPeriod period,
    required List<SyncOperation> pendingOps,
    required List<CategoryModel> categories,
  }) {
    if (pendingOps.isEmpty) return baseSlices;
    final catMap = {for (final c in categories) c.id: c};
    final byCat = <String, CategorySpendingSlice>{
      for (final s in baseSlices) (s.categoryId ?? '__uncat__'): s,
    };

    var changed = false;
    for (final op in pendingOps) {
      if (op.type != SyncOpType.postExpense) continue;
      final p = op.payload;
      final date = _parseDate(p, 'p_entry_date', op.createdAt);
      if (date.isBefore(period.startUtc) || !date.isBefore(period.endUtc)) continue;
      final catId = _str(p, 'p_category_id');
      final key = catId ?? '__uncat__';
      final amt = _money(p, 'p_amount', currencyCode);
      final existing = byCat[key];
      if (existing != null) {
        byCat[key] = CategorySpendingSlice(
          categoryId: existing.categoryId,
          categoryName: existing.categoryName,
          categoryNameAr: existing.categoryNameAr,
          colorHex: existing.colorHex,
          totalAmount: existing.totalAmount + amt,
          transactionCount: existing.transactionCount + 1,
        );
      } else {
        final cat = catId != null ? catMap[catId] : null;
        byCat[key] = CategorySpendingSlice(
          categoryId: catId,
          categoryName: cat?.name ?? 'Uncategorized',
          categoryNameAr: cat?.nameAr ?? 'غير مصنف',
          colorHex: cat?.colorHex ?? '#64748B',
          totalAmount: amt,
          transactionCount: 1,
        );
      }
      changed = true;
    }

    if (!changed) return baseSlices;
    final out = byCat.values.toList()
      ..sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
    return out;
  }

  /// Applies pending offline expenses onto Spending by Project slices.
  static List<ProjectSpendingSlice> applyToSpendingByProject({
    required List<ProjectSpendingSlice> baseSlices,
    required String currencyCode,
    required DashboardPeriod period,
    required List<SyncOperation> pendingOps,
    required List<ProjectSummary> projects,
  }) {
    if (pendingOps.isEmpty) return baseSlices;
    final projMap = {for (final p in projects) p.id: p};
    final byProj = <String, ProjectSpendingSlice>{
      for (final s in baseSlices) (s.projectId ?? '__unassigned__'): s,
    };

    var changed = false;
    void adjust(String? projectId, Money delta, int countDelta) {
      final key = projectId ?? '__unassigned__';
      final existing = byProj[key];
      if (existing != null) {
        final nextAmt = existing.totalAmount + delta;
        final nextCnt = (existing.transactionCount + countDelta).clamp(0, 1 << 30);
        if (!nextAmt.isPositive) {
          byProj.remove(key);
        } else {
          byProj[key] = ProjectSpendingSlice(
            projectId: existing.projectId,
            projectName: existing.projectName,
            projectNameAr: existing.projectNameAr,
            colorHex: existing.colorHex,
            icon: existing.icon,
            totalAmount: nextAmt,
            transactionCount: nextCnt,
          );
        }
      } else if (delta.isPositive) {
        final proj = projectId != null ? projMap[projectId] : null;
        byProj[key] = ProjectSpendingSlice(
          projectId: projectId,
          projectName: proj?.name ?? 'Other Expenses',
          projectNameAr: proj?.name ?? 'مصاريف أخرى',
          colorHex: proj?.colorHex ?? '#64748B',
          icon: proj?.icon ?? 'category',
          totalAmount: delta,
          transactionCount: countDelta.clamp(1, 1 << 30),
        );
      }
      changed = true;
    }

    for (final op in pendingOps) {
      final p = op.payload;
      final date = _parseDate(p, 'p_entry_date', op.createdAt);
      if (op.type == SyncOpType.postExpense) {
        if (date.isBefore(period.startUtc) || !date.isBefore(period.endUtc)) continue;
        adjust(_str(p, 'p_project_id'), _money(p, 'p_amount', currencyCode), 1);
      } else if (op.type == SyncOpType.editJournalEntry ||
          op.type == SyncOpType.reverseJournalEntry) {
        final origDate = _parseDate(p, '_orig_entry_date', op.createdAt);
        if (_str(p, '_orig_entry_type') == 'expense' &&
            !origDate.isBefore(period.startUtc) &&
            origDate.isBefore(period.endUtc)) {
          adjust(_str(p, '_orig_project_id'), _neg(_money(p, '_orig_amount', currencyCode)), -1);
        }
        if (op.type == SyncOpType.editJournalEntry &&
            _str(p, 'p_entry_type') == 'expense' &&
            !date.isBefore(period.startUtc) &&
            date.isBefore(period.endUtc)) {
          adjust(_str(p, 'p_project_id'), _money(p, 'p_amount', currencyCode), 1);
        }
      }
    }

    if (!changed) return baseSlices;
    final out = byProj.values.toList()
      ..sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
    return out;
  }

  /// Converts queued offline transactions into [TransactionRecord]s (`isPendingLocal: true`).
  static List<TransactionRecord> pendingAsTransactions({
    required List<SyncOperation> pendingOps,
    required List<FinancialAccount> accounts,
    required List<CategoryModel> categories,
    required List<ProjectSummary> projects,
    String fallbackCurrency = 'EGP',
  }) {
    if (pendingOps.isEmpty) return const [];
    final accMap = {for (final a in accounts) a.id: a};
    final catMap = {for (final c in categories) c.id: c};
    final projMap = {for (final p in projects) p.id: p};
    final records = <TransactionRecord>[];

    for (final op in pendingOps) {
      final p = op.payload;
      JournalEntryType? entryType;
      String? accountId;
      String? counterpartyId;
      Money fee = Money.zero(currencyCode: fallbackCurrency);

      switch (op.type) {
        case SyncOpType.postIncome:
          entryType = JournalEntryType.income;
          accountId = _str(p, 'p_account_id');
        case SyncOpType.postExpense:
          entryType = JournalEntryType.expense;
          accountId = _str(p, 'p_account_id');
        case SyncOpType.postTransfer:
          entryType = JournalEntryType.transfer;
          accountId = _str(p, 'p_source_account_id') ?? _str(p, 'p_from_account_id');
          counterpartyId = _str(p, 'p_destination_account_id') ?? _str(p, 'p_to_account_id');
        case SyncOpType.postAdjustment:
          entryType = JournalEntryType.adjustment;
          accountId = _str(p, 'p_account_id');
        case SyncOpType.editJournalEntry:
          final rawType = _str(p, 'p_entry_type');
          if (rawType == null) continue;
          entryType = JournalEntryType.fromDb(rawType);
          accountId = _str(p, 'p_account_id');
          counterpartyId = _str(p, 'p_counterparty_account_id');
        case SyncOpType.payCircleContribution:
          entryType = JournalEntryType.circleContribution;
          accountId = _str(p, 'p_account_id');
        case SyncOpType.receiveCirclePayout:
          entryType = JournalEntryType.circlePayout;
          final allocs = _allocations(p);
          if (allocs.isNotEmpty) {
            accountId = _str(allocs.first, 'account_id');
          }
        default:
          continue;
      }

      final acc = accountId != null ? accMap[accountId] : null;
      final counterAcc = counterpartyId != null ? accMap[counterpartyId] : null;
      final cur = acc?.currencyCode ??
          _str(p, '_currency_code') ??
          _str(p, '_orig_currency_code') ??
          fallbackCurrency;
      final catId = _str(p, 'p_category_id');
      final cat = catId != null ? catMap[catId] : null;
      final projId = _str(p, 'p_project_id');
      final proj = projId != null ? projMap[projId] : null;
      if (op.type == SyncOpType.postTransfer || entryType == JournalEntryType.transfer) {
        fee = _money(p, 'p_fee_amount', cur);
      } else {
        fee = Money.zero(currencyCode: cur);
      }

      final Money txAmount;
      final String txDesc;
      if (op.type == SyncOpType.payCircleContribution) {
        txAmount = _money(p, 'p_amount', cur);
        final cName = _str(p, '_circle_name') ?? 'الجمعية';
        final mNum = (p['p_month_number'] as num?)?.toInt() ?? 1;
        txDesc = '$cName — قسط شهر $mNum';
      } else if (op.type == SyncOpType.receiveCirclePayout) {
        txAmount = _money(p, '_total_amount', cur);
        final cName = _str(p, '_circle_name') ?? 'الجمعية';
        final mNum = (p['p_month_number'] as num?)?.toInt() ?? 1;
        txDesc = '$cName — قبض دور شهر $mNum';
      } else {
        txAmount = _money(p, 'p_amount', cur);
        txDesc = _str(p, 'p_description') ?? _str(p, 'p_reason') ?? '';
      }

      records.add(
        TransactionRecord(
          id: 'pending_${op.id}',
          userId: op.userId,
          entryType: entryType,
          status: JournalEntryStatus.posted,
          entryDate: _parseDate(p, 'p_entry_date', op.createdAt),
          currencyCode: cur,
          amount: txAmount,
          feeAmount: fee,
          description: txDesc,
          notes: _str(p, 'p_notes'),
          accountId: accountId,
          accountName: acc?.name,
          counterpartyAccountId: counterpartyId,
          counterpartyAccountName: counterAcc?.name,
          categoryId: catId,
          categoryName: cat?.name,
          categoryNameAr: cat?.nameAr,
          categoryColorHex: cat?.colorHex,
          projectId: projId,
          projectName: proj?.name,
          projectColorHex: proj?.colorHex,
          projectIcon: proj?.icon,
          isPendingLocal: true,
        ),
      );
    }

    return records;
  }

  /// Returns IDs of server transactions superseded by a pending offline edit or delete.
  static Set<String> supersededEntryIds(List<SyncOperation> pendingOps) {
    final ids = <String>{};
    for (final op in pendingOps) {
      if (op.type == SyncOpType.editJournalEntry ||
          op.type == SyncOpType.reverseJournalEntry) {
        final id = _str(op.payload, 'p_entry_id');
        if (id != null) ids.add(id);
      }
    }
    return ids;
  }

  /// Filters and sorts a list of [TransactionRecord]s in memory (used for offline queries
  /// and matching pending local transactions against the active [TransactionFilter]).
  static List<TransactionRecord> filterAndSortTransactions(
    List<TransactionRecord> items,
    TransactionFilter filter,
  ) {
    final start = filter.effectiveStart;
    final end = filter.effectiveEndExclusive;
    final minVal = filter.minAmount != null && filter.minAmount!.trim().isNotEmpty
        ? double.tryParse(filter.minAmount!.trim())
        : null;
    final maxVal = filter.maxAmount != null && filter.maxAmount!.trim().isNotEmpty
        ? double.tryParse(filter.maxAmount!.trim())
        : null;
    final q = filter.searchQuery.trim().toLowerCase();

    final filtered = items.where((t) {
      if (!filter.includeReversed &&
          (t.status != JournalEntryStatus.posted || t.entryType == JournalEntryType.reversal)) {
        return false;
      }
      if (start != null && t.entryDate.isBefore(start)) return false;
      if (end != null && !t.entryDate.isBefore(end)) return false;
      if (filter.accountId != null &&
          t.accountId != filter.accountId &&
          t.counterpartyAccountId != filter.accountId) {
        return false;
      }
      if (filter.entryType != null && t.entryType != filter.entryType) return false;
      if (filter.categoryId != null && t.categoryId != filter.categoryId) return false;
      if (filter.withoutProjectOnly && t.projectId != null) return false;
      if (filter.projectId != null && t.projectId != filter.projectId) return false;
      if (minVal != null || maxVal != null) {
        final v = double.tryParse(t.amount.toDbString()) ?? 0;
        if (minVal != null && v < minVal) return false;
        if (maxVal != null && v > maxVal) return false;
      }
      if (q.isNotEmpty) {
        final inDesc = t.description.toLowerCase().contains(q);
        final inNotes = (t.notes ?? '').toLowerCase().contains(q);
        if (!inDesc && !inNotes) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (filter.sortOrder) {
        case TransactionSortOrder.dateDesc:
          return b.entryDate.compareTo(a.entryDate);
        case TransactionSortOrder.dateAsc:
          return a.entryDate.compareTo(b.entryDate);
        case TransactionSortOrder.amountDesc:
          return b.amount.compareTo(a.amount);
        case TransactionSortOrder.amountAsc:
          return a.amount.compareTo(b.amount);
      }
    });

    return filtered;
  }
}
