import 'dart:convert';
import 'package:csv/csv.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../accounts/domain/account_model.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../transactions/domain/transaction_model.dart';
import '../../../domain/financial_engine/ledger_models.dart';
import '../../../domain/financial_engine/money.dart';

class ExportResult {
  const ExportResult({
    required this.fileName,
    required this.mimeType,
    this.savedUri,
    this.savedToDeviceDownloads = false,
  });

  final String fileName;
  final String mimeType;
  final String? savedUri;
  final bool savedToDeviceDownloads;
}

class ExportService {
  const ExportService();

  static const _downloadsChannel = MethodChannel('com.mizan.app/downloads');

  /// Saves [bytes] directly into the phone's Downloads/Mizan folder on Android (no Share Sheet!),
  /// triggers automatic browser download on Flutter Web, and falls back cleanly on other platforms.
  Future<ExportResult> saveOrDownloadFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final uri = await _downloadsChannel.invokeMethod<String>('saveToDownloads', {
          'bytes': bytes,
          'fileName': fileName,
          'mimeType': mimeType,
        });
        if (uri != null && uri.isNotEmpty) {
          return ExportResult(
            fileName: fileName,
            mimeType: mimeType,
            savedUri: uri,
            savedToDeviceDownloads: true,
          );
        }
      } catch (_) {
        // Fallback to system share if native save fails on an unusual OEM ROM
      }
    }

    await Printing.sharePdf(bytes: bytes, filename: fileName);
    return ExportResult(
      fileName: fileName,
      mimeType: mimeType,
      savedToDeviceDownloads: kIsWeb,
    );
  }

  /// Opens a previously saved Android content URI directly in the device's default viewer.
  Future<bool> openSavedFile(ExportResult result) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || result.savedUri == null) {
      return false;
    }
    try {
      final opened = await _downloadsChannel.invokeMethod<bool>('openContentUri', {
        'uri': result.savedUri,
        'mimeType': result.mimeType,
      });
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Generates RFC-4180 CSV text of transactions using exact decimal values.
  String buildTransactionsCsv(List<TransactionRecord> transactions) {
    final rows = <List<dynamic>>[
      [
        'Date',
        'Type',
        'Status',
        'Amount',
        'Fee',
        'Currency',
        'Account',
        'Counterparty Account',
        'Category',
        'Description',
        'Notes',
      ],
      ...transactions.map((t) => [
            DateFormat('yyyy-MM-dd HH:mm').format(t.entryDate.toLocal()),
            t.entryType.dbValue,
            t.status.dbValue,
            t.amount.toDbString(),
            t.feeAmount.toDbString(),
            t.currencyCode,
            t.accountName ?? '',
            t.counterpartyAccountName ?? '',
            t.categoryName ?? '',
            t.description,
            t.notes ?? '',
          ]),
    ];
    return csv.encode(rows);
  }

  Future<ExportResult> shareCsv(List<TransactionRecord> transactions) async {
    final text = buildTransactionsCsv(transactions);
    // Include UTF-8 BOM so Excel renders Arabic descriptions cleanly
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    return saveOrDownloadFile(
      bytes: bytes,
      fileName: 'mizan_transactions_$stamp.csv',
      mimeType: 'text/csv',
    );
  }

  Future<({pw.Font regular, pw.Font bold})> _loadUnicodeFonts({
    ByteData? regularFontOverride,
    ByteData? boldFontOverride,
  }) async {
    final regData = regularFontOverride ?? await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
    final boldData = boldFontOverride ?? await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
    return (
      regular: pw.Font.ttf(regData),
      bold: pw.Font.ttf(boldData),
    );
  }

  /// Generates a clean bilingual (English LTR / Arabic RTL) financial summary PDF report
  /// with embedded full-Unicode TrueType fonts (`Amiri-Regular.ttf` & `Amiri-Bold.ttf`).
  Future<Uint8List> buildFinancialReportPdf({
    required DashboardSummary summary,
    required List<FinancialAccount> accounts,
    required List<TransactionRecord> transactions,
    required String periodLabel,
    bool isArabic = false,
    ByteData? regularFontOverride,
    ByteData? boldFontOverride,
  }) async {
    final fonts = await _loadUnicodeFonts(
      regularFontOverride: regularFontOverride,
      boldFontOverride: boldFontOverride,
    );

    final theme = pw.ThemeData.withFont(
      base: fonts.regular,
      bold: fonts.bold,
      italic: fonts.regular,
      boldItalic: fonts.bold,
    );

    final localeCode = isArabic ? 'ar' : 'en';
    final textDir = isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr;

    final doc = pw.Document(theme: theme);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: textDir,
        margin: const pw.EdgeInsets.all(28),
        footer: (context) => pw.Align(
          alignment: isArabic ? pw.Alignment.centerLeft : pw.Alignment.centerRight,
          child: pw.Text(
            '${isArabic ? 'صفحة' : 'Page'} ${context.pageNumber} / ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment:
                    isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    isArabic ? 'التقرير المالي — ميزان' : 'MIZAN FINANCIAL REPORT',
                    style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.Text(
                    isArabic
                        ? 'الفترة: $periodLabel  |  العملة: ${summary.currencyCode}'
                        : 'Period: $periodLabel  |  Currency: ${summary.currencyCode}',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ],
              ),
              pw.Text(
                DateFormat('yyyy-MM-dd').format(DateTime.now()),
                style: const pw.TextStyle(fontSize: 10),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(color: PdfColors.teal700, thickness: 1.2),
          pw.SizedBox(height: 12),
          pw.Text(
            isArabic ? 'ملخص المركز المالي' : 'Financial Position',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: isArabic ? ['البند', 'المبلغ'] : ['Metric', 'Amount'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
            cellAlignment: isArabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            data: [
              [
                isArabic ? 'صافي الثروة' : 'Total Net Worth',
                summary.netWorth.format(locale: localeCode),
              ],
              [
                isArabic ? 'إجمالي الأصول' : 'Total Assets',
                summary.totalAssets.format(locale: localeCode),
              ],
              [
                isArabic ? 'إجمالي الالتزامات' : 'Total Liabilities',
                summary.totalLiabilities.format(locale: localeCode),
              ],
              [
                isArabic ? 'أموال لي عند الآخرين' : 'Money Owed to Me',
                summary.moneyOwedToMe.format(locale: localeCode),
              ],
              [
                isArabic ? 'ديون عليّ' : 'Money I Owe',
                summary.moneyIOwe.format(locale: localeCode),
              ],
              [
                isArabic ? 'دخل الفترة' : 'Period Income',
                summary.periodIncome.format(locale: localeCode),
              ],
              [
                isArabic ? 'مصروفات الفترة' : 'Period Expenses',
                summary.periodExpenses.format(locale: localeCode),
              ],
              [
                isArabic ? 'صافي التدفق النقدي' : 'Net Cash Flow',
                summary.netCashFlow.format(locale: localeCode, signed: true),
              ],
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            isArabic ? 'الحسابات المالية' : 'Accounts',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: isArabic
                ? ['الحساب', 'النوع', 'العملة', 'الرصيد']
                : ['Name', 'Type', 'Currency', 'Balance'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
            cellAlignment: isArabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            data: accounts
                .map((a) => [
                      a.name,
                      a.type.dbValue,
                      a.currencyCode,
                      a.balance.format(locale: localeCode),
                    ])
                .toList(),
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            isArabic ? 'أحدث المعاملات' : 'Recent Transactions',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: isArabic
                ? ['التاريخ', 'النوع', 'الحساب', 'الوصف', 'المبلغ']
                : ['Date', 'Type', 'Account', 'Description', 'Amount'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
            cellAlignment: isArabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            data: transactions
                .take(50)
                .map((t) => [
                      DateFormat('yyyy-MM-dd').format(t.entryDate.toLocal()),
                      t.entryType.dbValue,
                      t.accountName ?? '-',
                      t.description.isEmpty ? '-' : t.description,
                      t.amount.format(locale: localeCode),
                    ])
                .toList(),
          ),
        ],
      ),
    );
    return doc.save();
  }

  Future<ExportResult> sharePdfReport({
    required DashboardSummary summary,
    required List<FinancialAccount> accounts,
    required List<TransactionRecord> transactions,
    required String periodLabel,
    bool isArabic = false,
  }) async {
    final bytes = await buildFinancialReportPdf(
      summary: summary,
      accounts: accounts,
      transactions: transactions,
      periodLabel: periodLabel,
      isArabic: isArabic,
    );
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    return saveOrDownloadFile(
      bytes: bytes,
      fileName: 'mizan_report_$stamp.pdf',
      mimeType: 'application/pdf',
    );
  }

  /// Generates a formatted, print-ready Transactions Statement PDF (English LTR or Arabic RTL)
  /// with embedded Unicode TrueType fonts, summary totals per currency, alternating row shading,
  /// and page numbering.
  Future<Uint8List> buildTransactionsStatementPdf({
    required List<TransactionRecord> transactions,
    required String filterSummary,
    bool isArabic = false,
    ByteData? regularFontOverride,
    ByteData? boldFontOverride,
  }) async {
    final fonts = await _loadUnicodeFonts(
      regularFontOverride: regularFontOverride,
      boldFontOverride: boldFontOverride,
    );

    final theme = pw.ThemeData.withFont(
      base: fonts.regular,
      bold: fonts.bold,
      italic: fonts.regular,
      boldItalic: fonts.bold,
    );

    final localeCode = isArabic ? 'ar' : 'en';
    final textDir = isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr;

    // Aggregate posted income & expenses strictly per currency (never mixing currencies)
    final currencies = transactions.map((t) => t.currencyCode).toSet().toList()..sort();
    final summaryRows = <List<String>>[];
    for (final cur in currencies) {
      var inc = Money.zero(currencyCode: cur);
      var exp = Money.zero(currencyCode: cur);
      var count = 0;
      for (final t in transactions) {
        if (t.currencyCode != cur || t.isReversed) continue;
        count++;
        if (t.entryType == JournalEntryType.income) {
          inc = inc + t.amount;
        } else if (t.entryType == JournalEntryType.expense) {
          exp = exp + t.amount;
        } else if (t.entryType == JournalEntryType.transfer && t.feeAmount.isPositive) {
          exp = exp + t.feeAmount;
        }
      }
      final net = inc - exp;
      summaryRows.add([
        cur,
        '$count',
        inc.format(locale: localeCode),
        exp.format(locale: localeCode),
        net.format(locale: localeCode, signed: true),
      ]);
    }

    String typeLabel(JournalEntryType type) {
      if (!isArabic) {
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
        JournalEntryType.adjustment => 'تسوية',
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

    final doc = pw.Document(theme: theme);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: textDir,
        margin: const pw.EdgeInsets.all(26),
        header: (context) => pw.Column(
          crossAxisAlignment:
              isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment:
                      isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      isArabic ? 'كشف حساب المعاملات — ميزان' : 'MIZAN — TRANSACTIONS STATEMENT',
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.teal800,
                      ),
                    ),
                    pw.Text(
                      filterSummary,
                      style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
                    ),
                  ],
                ),
                pw.Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Divider(color: PdfColors.teal700, thickness: 1.2),
            pw.SizedBox(height: 8),
          ],
        ),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              isArabic ? 'تم التصدير من تطبيق ميزان للإدارة المالية' : 'Generated by Mizan Personal Finance',
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
            ),
            pw.Text(
              '${isArabic ? 'صفحة' : 'Page'} ${context.pageNumber} / ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
            ),
          ],
        ),
        build: (context) => [
          if (summaryRows.isNotEmpty) ...[
            pw.Text(
              isArabic ? 'ملخص المعاملات' : 'Statement Summary',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headers: isArabic
                  ? ['العملة', 'العدد', 'إجمالي الدخل', 'إجمالي المصروفات', 'صافي التدفق']
                  : ['Currency', 'Count', 'Total Income', 'Total Expenses', 'Net Cash Flow'],
              headerStyle: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              cellAlignment: isArabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
              oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
              data: summaryRows,
            ),
            pw.SizedBox(height: 16),
          ],
          pw.Text(
            isArabic
                ? 'سجل المعاملات التفصيلي (${transactions.length})'
                : 'Transaction Details (${transactions.length})',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: isArabic
                ? ['التاريخ', 'النوع', 'الحساب', 'التصنيف / المشروع', 'الوصف', 'المبلغ']
                : ['Date', 'Type', 'Account', 'Category / Project', 'Description', 'Amount'],
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            cellStyle: const pw.TextStyle(fontSize: 8.8),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            cellAlignment: isArabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
            data: transactions.map((t) {
              final accountLabel = t.counterpartyAccountName != null
                  ? '${t.accountName ?? '-'} -> ${t.counterpartyAccountName}'
                  : (t.accountName ?? '-');
              final catName = (isArabic && t.categoryNameAr != null && t.categoryNameAr!.isNotEmpty)
                  ? t.categoryNameAr!
                  : (t.categoryName ?? '-');
              final catProj = t.projectName != null ? '$catName (${t.projectName})' : catName;
              final desc = t.description.isEmpty ? '-' : t.description;
              final amtText = t.feeAmount.isPositive
                  ? '${t.amount.format(locale: localeCode)} (+${t.feeAmount.format(locale: localeCode)})'
                  : t.amount.format(locale: localeCode);

              return [
                DateFormat('yyyy-MM-dd').format(t.entryDate.toLocal()),
                typeLabel(t.entryType),
                accountLabel,
                catProj,
                desc,
                amtText,
              ];
            }).toList(),
          ),
        ],
      ),
    );
    return doc.save();
  }

  Future<ExportResult> shareTransactionsPdf({
    required List<TransactionRecord> transactions,
    required String filterSummary,
    bool isArabic = false,
  }) async {
    final bytes = await buildTransactionsStatementPdf(
      transactions: transactions,
      filterSummary: filterSummary,
      isArabic: isArabic,
    );
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    return saveOrDownloadFile(
      bytes: bytes,
      fileName: 'mizan_transactions_$stamp.pdf',
      mimeType: 'application/pdf',
    );
  }
}
