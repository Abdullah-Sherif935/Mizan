import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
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
    final bytes = Uint8List.fromList(utf8.encode(text));
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'mizan_transactions_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv',
    );
  }

  /// Generates a clean financial summary PDF report.
  Future<Uint8List> buildFinancialReportPdf({
    required DashboardSummary summary,
    required List<FinancialAccount> accounts,
    required List<TransactionRecord> transactions,
    required String periodLabel,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'MIZAN FINANCIAL REPORT',
                    style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.Text('Period: $periodLabel  |  Currency: ${summary.currencyCode}'),
                ],
              ),
              pw.Text(DateFormat('yyyy-MM-dd').format(DateTime.now())),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Divider(),
          pw.SizedBox(height: 12),
          pw.Text('Financial Position', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: ['Metric', 'Amount'],
            data: [
              ['Total Net Worth', summary.netWorth.format()],
              ['Total Assets', summary.totalAssets.format()],
              ['Total Liabilities', summary.totalLiabilities.format()],
              ['Money Owed to Me', summary.moneyOwedToMe.format()],
              ['Money I Owe', summary.moneyIOwe.format()],
              ['Period Income', summary.periodIncome.format()],
              ['Period Expenses', summary.periodExpenses.format()],
              ['Net Cash Flow', summary.netCashFlow.format(signed: true)],
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Text('Accounts', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: ['Name', 'Type', 'Currency', 'Balance'],
            data: accounts
                .map((a) => [a.name, a.type.dbValue, a.currencyCode, a.balance.format()])
                .toList(),
          ),
          pw.SizedBox(height: 18),
          pw.Text('Recent Transactions', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Type', 'Account', 'Description', 'Amount'],
            data: transactions
                .take(40)
                .map((t) => [
                      DateFormat('yyyy-MM-dd').format(t.entryDate.toLocal()),
                      t.entryType.dbValue,
                      t.accountName ?? '-',
                      t.description,
                      t.amount.format(),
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
  }) async {
    final bytes = await buildFinancialReportPdf(
      summary: summary,
      accounts: accounts,
      transactions: transactions,
      periodLabel: periodLabel,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'mizan_report_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
    );
  }
}
