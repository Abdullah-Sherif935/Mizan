import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/ledger_models.dart';
import 'package:mizan/domain/financial_engine/money.dart';
import 'package:mizan/features/accounts/domain/account_model.dart';
import 'package:mizan/features/dashboard/data/dashboard_repository.dart';
import 'package:mizan/features/reports/data/export_service.dart';
import 'package:mizan/features/transactions/domain/transaction_model.dart';

void main() {
  const service = ExportService();

  test('CSV export preserves exact decimal strings and headers', () {
    final csvText = service.buildTransactionsCsv([
      TransactionRecord(
        id: 't1',
        userId: 'u1',
        entryType: JournalEntryType.expense,
        status: JournalEntryStatus.posted,
        entryDate: DateTime.utc(2026, 12, 15, 10, 30),
        currencyCode: 'EGP',
        amount: Money.parse('245.75', currencyCode: 'EGP'),
        feeAmount: Money.zero(currencyCode: 'EGP'),
        description: 'Supermarket Groceries',
        accountName: 'Cash Wallet',
        categoryName: 'Groceries',
      ),
    ]);

    expect(csvText, contains('Date,Type,Status,Amount'));
    expect(csvText, contains('245.7500'));
    expect(csvText, contains('Supermarket Groceries'));
  });

  test('PDF financial report generates non-empty valid PDF bytes', () async {
    final pdfBytes = await service.buildFinancialReportPdf(
      summary: DashboardSummary.empty('EGP'),
      accounts: [
        FinancialAccount(
          id: 'a1',
          userId: 'u1',
          ledgerAccountId: 'l1',
          name: 'Salary Bank',
          type: FinancialAccountType.bank,
          isLiability: false,
          currencyCode: 'EGP',
          openingBalance: Money.parse('10000', currencyCode: 'EGP'),
          balance: Money.parse('10000', currencyCode: 'EGP'),
          amountOwed: Money.zero(currencyCode: 'EGP'),
          icon: 'account_balance',
          colorHex: '#0F766E',
          includeInNetWorth: true,
          isArchived: false,
          sortOrder: 0,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ],
      transactions: const [],
      periodLabel: 'December 2026',
    );

    expect(pdfBytes.length, greaterThan(500));
    // Standard PDF magic header "%PDF"
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });
}
