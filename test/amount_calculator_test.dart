import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/shared/widgets/mizan_amount_field.dart';

void main() {
  group('AmountExpressionEvaluator (Decimal-exact fintech calculator)', () {
    test('adds multiple numbers cleanly on top of an existing value', () {
      expect(AmountExpressionEvaluator.evaluate('1420+200+80'), Decimal.parse('1700'));
      expect(AmountExpressionEvaluator.formatClean(AmountExpressionEvaluator.evaluate('1420+200+80')!), '1700');
    });

    test('respects operator precedence (multiply/divide before add/subtract)', () {
      expect(AmountExpressionEvaluator.evaluate('100+3×50'), Decimal.parse('250'));
      expect(AmountExpressionEvaluator.evaluate('1000-200÷4'), Decimal.parse('950'));
      expect(AmountExpressionEvaluator.evaluate('12.5×4+50'), Decimal.parse('100'));
    });

    test('avoids IEEE-754 floating-point drift (0.1 + 0.2 == 0.3)', () {
      final res = AmountExpressionEvaluator.evaluate('0.1+0.2');
      expect(res, Decimal.parse('0.3'));
      expect(AmountExpressionEvaluator.formatClean(res!), '0.3');
    });

    test('handles trailing incomplete operators gracefully during live typing', () {
      expect(AmountExpressionEvaluator.evaluate('500+'), Decimal.parse('500'));
      expect(AmountExpressionEvaluator.evaluate('500+250×'), Decimal.parse('750'));
    });

    test('handles Arabic-Indic digits and negative values', () {
      expect(AmountExpressionEvaluator.evaluate('٢٠٠٠+٥٠٠'), Decimal.parse('2500'));
      expect(AmountExpressionEvaluator.evaluate('-500+200'), Decimal.parse('-300'));
    });

    test('returns null cleanly on division by zero', () {
      expect(AmountExpressionEvaluator.evaluate('100÷0'), isNull);
    });
  });
}
