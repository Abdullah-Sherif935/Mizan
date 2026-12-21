import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/core/widget/home_widget_service.dart';
import 'package:mizan/domain/financial_engine/money.dart';

void main() {
  group('HomeWidgetService formatting & action mapping', () {
    test('formats whole amounts cleanly without .00 and preserves fractional precision', () {
      expect(formatWidgetAmount(Money.parse('12454.00', currencyCode: 'EGP')), '12,454');
      expect(formatWidgetAmount(Money.parse('15380', currencyCode: 'EGP')), '15,380');
      expect(formatWidgetAmount(Money.parse('1208.50', currencyCode: 'EGP')), '1,208.50');
      expect(formatWidgetAmount(Money.parse('-8274.00', currencyCode: 'EGP')), '-8,274');
      expect(formatWidgetAmount(Money.parse('0.00', currencyCode: 'EGP')), '0');
    });

    test('generates Arabic and English labels for Monthly, Yearly, and All-Time widget modes', () {
      final date = DateTime(2026, 12, 21);

      final ar = buildWidgetPeriodLabels(now: date, isAr: true);
      expect(ar.monthly, 'ديسمبر 2026 • شهري');
      expect(ar.yearly, '2026 • سنوي');
      expect(ar.all, 'كل الأوقات • الكل');

      final en = buildWidgetPeriodLabels(now: date, isAr: false);
      expect(en.monthly, 'Dec 2026 • Monthly');
      expect(en.yearly, '2026 • Yearly');
      expect(en.all, 'All Time • All');
    });

    test('maps quick-action intents to Expense (0) and Income (1) tabs accurately', () {
      expect(widgetActionToTransactionTab('add_expense'), 0);
      expect(widgetActionToTransactionTab('add_income'), 1);
      expect(widgetActionToTransactionTab('open_home'), isNull);
      expect(widgetActionToTransactionTab(null), isNull);
    });

    test('serializes HomeWidgetPayload cleanly for Android MethodChannel', () {
      const payload = HomeWidgetPayload(
        isAr: true,
        hideBalances: false,
        totalBalance: '5,226',
        monthlyLabel: 'ديسمبر 2026 • شهري',
        monthlyIncome: '15,380',
        monthlyExpenses: '12,454',
        yearlyLabel: '2026 • سنوي',
        yearlyIncome: '128,630',
        yearlyExpenses: '133,904',
        allLabel: 'كل الأوقات • الكل',
        allIncome: '128,630',
        allExpenses: '133,904',
      );
      final map = payload.toChannelMap();
      expect(map['isAr'], isTrue);
      expect(map['totalBalance'], '5,226');
      expect(map['monthlyIncome'], '15,380');
      expect(map['yearlyExpenses'], '133,904');
      expect(map['allLabel'], 'كل الأوقات • الكل');
    });
  });
}
