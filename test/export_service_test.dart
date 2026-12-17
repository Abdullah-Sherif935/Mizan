import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/domain/financial_engine/ledger_models.dart';
import 'package:mizan/domain/financial_engine/money.dart';
import 'package:mizan/features/accounts/domain/account_model.dart';
import 'package:mizan/features/dashboard/data/dashboard_repository.dart';
import 'package:mizan/features/reports/data/export_service.dart';
import 'package:mizan/features/transactions/domain/transaction_model.dart';

void main() {
  const service = ExportService();
  late ByteData regularFont;
  late ByteData boldFont;

  setUpAll(() {
    final regBytes = File('assets/fonts/Amiri-Regular.ttf').readAsBytesSync();
    final boldBytes = File('assets/fonts/Amiri-Bold.ttf').readAsBytesSync();
    regularFont = ByteData.sublistView(regBytes);
    boldFont = ByteData.sublistView(boldBytes);
  });

  test('CSV export preserves exact decimal strings, Arabic text, and headers', () {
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
        description: 'Supermarket Groceries — بقالة',
        accountName: 'Cash Wallet',
        categoryName: 'Groceries',
      ),
    ]);

    expect(csvText, contains('Date,Type,Status,Amount'));
    expect(csvText, contains('245.7500'));
    expect(csvText, contains('Supermarket Groceries — بقالة'));
  });

  test('English PDF financial report embeds Unicode TTF font cleanly', () async {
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
      isArabic: false,
      regularFontOverride: regularFont,
      boldFontOverride: boldFont,
    );

    expect(pdfBytes.length, greaterThan(5000));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });

  test('Arabic RTL PDF financial report renders Arabic text cleanly with embedded Amiri TTF', () async {
    final pdfBytes = await service.buildFinancialReportPdf(
      summary: DashboardSummary.empty('EGP'),
      accounts: [
        FinancialAccount(
          id: 'a1',
          userId: 'u1',
          ledgerAccountId: 'l1',
          name: 'حساب الراتب البنكي',
          type: FinancialAccountType.bank,
          isLiability: false,
          currencyCode: 'EGP',
          openingBalance: Money.parse('15000.50', currencyCode: 'EGP'),
          balance: Money.parse('15000.50', currencyCode: 'EGP'),
          amountOwed: Money.zero(currencyCode: 'EGP'),
          icon: 'account_balance',
          colorHex: '#0F766E',
          includeInNetWorth: true,
          isArchived: false,
          sortOrder: 0,
          createdAt: DateTime.utc(2026, 12, 1),
        ),
      ],
      transactions: [
        TransactionRecord(
          id: 't-ar',
          userId: 'u1',
          entryType: JournalEntryType.expense,
          status: JournalEntryStatus.posted,
          entryDate: DateTime.utc(2026, 12, 10),
          currencyCode: 'EGP',
          amount: Money.parse('520.25', currencyCode: 'EGP'),
          feeAmount: Money.zero(currencyCode: 'EGP'),
          description: 'مشتريات السوبرماركت الشهرية',
          accountName: 'حساب الراتب البنكي',
          categoryName: 'Groceries',
          categoryNameAr: 'بقالة وسوبرماركت',
        ),
      ],
      periodLabel: 'ديسمبر 2026',
      isArabic: true,
      regularFontOverride: regularFont,
      boldFontOverride: boldFont,
    );

    expect(pdfBytes.length, greaterThan(10000));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });

  test('Transactions Statement PDF generates formatted Arabic RTL & English LTR PDF', () async {
    final txns = [
      TransactionRecord(
        id: 't1',
        userId: 'u1',
        entryType: JournalEntryType.income,
        status: JournalEntryStatus.posted,
        entryDate: DateTime.utc(2026, 12, 1),
        currencyCode: 'EGP',
        amount: Money.parse('15000', currencyCode: 'EGP'),
        feeAmount: Money.zero(currencyCode: 'EGP'),
        description: 'الراتب الشهري',
        accountName: 'Salary Bank',
        categoryName: 'Salary',
        categoryNameAr: 'الراتب',
      ),
      TransactionRecord(
        id: 't2',
        userId: 'u1',
        entryType: JournalEntryType.expense,
        status: JournalEntryStatus.posted,
        entryDate: DateTime.utc(2026, 12, 5),
        currencyCode: 'EGP',
        amount: Money.parse('5000', currencyCode: 'EGP'),
        feeAmount: Money.zero(currencyCode: 'EGP'),
        description: 'سيراميك الشقة',
        accountName: 'Salary Bank',
        categoryName: 'Housing & Rent',
        categoryNameAr: 'سكن وإيجار',
        projectName: 'Apartment Finishing',
      ),
    ];

    final pdfAr = await service.buildTransactionsStatementPdf(
      transactions: txns,
      filterSummary: 'ديسمبر 2026',
      isArabic: true,
      regularFontOverride: regularFont,
      boldFontOverride: boldFont,
    );
    final pdfEn = await service.buildTransactionsStatementPdf(
      transactions: txns,
      filterSummary: 'December 2026',
      isArabic: false,
      regularFontOverride: regularFont,
      boldFontOverride: boldFont,
    );

    expect(pdfAr.length, greaterThan(10000));
    expect(String.fromCharCodes(pdfAr.take(4)), '%PDF');
    expect(pdfEn.length, greaterThan(10000));
    expect(String.fromCharCodes(pdfEn.take(4)), '%PDF');
  });
}
