import 'dart:convert';
import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../accounts/domain/account_model.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../transactions/domain/transaction_model.dart';

class ExportService {
  const ExportService();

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

  Future<void> shareCsv(List<TransactionRecord> transactions) async {
    final text = buildTransactionsCsv(transactions);
    // Include UTF-8 BOM so Excel renders Arabic descriptions cleanly
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'mizan_transactions_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv',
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

  Future<void> sharePdfReport({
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
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'mizan_report_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
  }
}
