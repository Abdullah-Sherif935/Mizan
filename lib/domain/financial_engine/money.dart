import 'package:decimal/decimal.dart';
import 'package:decimal/intl.dart';
import 'package:intl/intl.dart';

/// Exception thrown when a monetary operation violates accounting invariants,
/// such as mixing currencies without an explicit exchange rate.
class CurrencyMismatchException implements Exception {
  CurrencyMismatchException(this.expected, this.actual);
  final String expected;
  final String actual;

  @override
  String toString() =>
      'CurrencyMismatchException: Cannot combine $expected and $actual without a defined exchange rate.';
}

/// Arbitrary-precision monetary value object backed by [Decimal].
/// Never uses IEEE-754 floating point arithmetic.
class Money implements Comparable<Money> {
  Money._(this.amount, this.currencyCode);

  factory Money.fromDecimal(Decimal amount, {String currencyCode = defaultCurrency}) {
    final normalizedCurrency = _normalizeCurrency(currencyCode);
    // Standard accounting scale: 4 decimal places max, rounded half-even / standard.
    return Money._(amount.round(scale: 4), normalizedCurrency);
  }

  factory Money.parse(String raw, {String currencyCode = defaultCurrency}) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) {
      throw FormatException('Empty monetary value');
    }
    final dec = Decimal.parse(cleaned);
    return Money.fromDecimal(dec, currencyCode: currencyCode);
  }

  factory Money.fromDynamic(dynamic value, {String currencyCode = defaultCurrency}) {
    if (value == null) {
      return Money.zero(currencyCode: currencyCode);
    }
    if (value is Money) {
      return value;
    }
    if (value is Decimal) {
      return Money.fromDecimal(value, currencyCode: currencyCode);
    }
    if (value is int) {
      return Money.fromDecimal(Decimal.fromInt(value), currencyCode: currencyCode);
    }
    return Money.parse(value.toString(), currencyCode: currencyCode);
  }

  factory Money.zero({String currencyCode = defaultCurrency}) =>
      Money._(Decimal.zero, _normalizeCurrency(currencyCode));

  static const String defaultCurrency = 'EGP';
  static const List<String> supportedCurrencies = ['EGP', 'USD', 'EUR', 'SAR', 'AED', 'GBP'];

  final Decimal amount;
  final String currencyCode;

  bool get isZero => amount == Decimal.zero;
  bool get isPositive => amount > Decimal.zero;
  bool get isNegative => amount < Decimal.zero;

  Money abs() => Money._(amount.abs(), currencyCode);
  Money negated() => Money._(-amount, currencyCode);

  Money roundToCurrencyPrecision({int scale = 2}) =>
      Money._(amount.round(scale: scale), currencyCode);

  Money operator +(Money other) {
    _assertSameCurrency(other);
    return Money._((amount + other.amount).round(scale: 4), currencyCode);
  }

  Money operator -(Money other) {
    _assertSameCurrency(other);
    return Money._((amount - other.amount).round(scale: 4), currencyCode);
  }

  Money multiplyBy(Decimal factor) =>
      Money._((amount * factor).round(scale: 4), currencyCode);

  /// Explicitly converts this [Money] into [targetCurrency] using an explicit positive [rate].
  /// 1 unit of [currencyCode] = [rate] units of [targetCurrency].
  Money convertTo(String targetCurrency, Decimal rate) {
    final normalizedTarget = _normalizeCurrency(targetCurrency);
    if (normalizedTarget == currencyCode) return this;
    if (rate <= Decimal.zero) {
      throw ArgumentError.value(rate, 'rate', 'Exchange rate must be strictly positive');
    }
    return Money._((amount * rate).round(scale: 4), normalizedTarget);
  }

  /// Database/API string representation (4 decimal places, exact decimal).
  String toDbString() => amount.toStringAsFixed(4);

  /// Display formatted string using [intl] and [DecimalFormatter].
  String format({String locale = 'en', bool showCurrency = true, bool signed = false}) {
    final rounded = amount.round(scale: 2);
    final absRounded = rounded.abs();
    final pattern = NumberFormat('#,##0.00', locale);
    final formatted = DecimalFormatter(pattern).format(absRounded);
    final sign = rounded < Decimal.zero
        ? '-'
        : (signed && rounded > Decimal.zero ? '+' : '');
    if (!showCurrency) {
      return '$sign$formatted';
    }
    return locale.startsWith('ar')
        ? '$sign$formatted ${_arabicSymbol(currencyCode)}'
        : '$sign$currencyCode $formatted';
  }

  static String _arabicSymbol(String code) {
    switch (code) {
      case 'EGP':
        return 'ج.م';
      case 'SAR':
        return 'ر.س';
      case 'AED':
        return 'د.إ';
      case 'USD':
        return 'دولار';
      case 'EUR':
        return 'يورو';
      case 'GBP':
        return 'ج.إ';
      default:
        return code;
    }
  }

  void _assertSameCurrency(Money other) {
    if (currencyCode != other.currencyCode) {
      throw CurrencyMismatchException(currencyCode, other.currencyCode);
    }
  }

  static String _normalizeCurrency(String code) {
    final normalized = code.trim().toUpperCase();
    if (normalized.length != 3) {
      throw ArgumentError.value(code, 'currencyCode', 'Currency code must be 3-letter ISO-4217');
    }
    return normalized;
  }

  @override
  int compareTo(Money other) {
    _assertSameCurrency(other);
    return amount.compareTo(other.amount);
  }

  bool operator >(Money other) => compareTo(other) > 0;
  bool operator >=(Money other) => compareTo(other) >= 0;
  bool operator <(Money other) => compareTo(other) < 0;
  bool operator <=(Money other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Money && amount == other.amount && currencyCode == other.currencyCode;

  @override
  int get hashCode => Object.hash(amount, currencyCode);

  @override
  String toString() => '${amount.toStringAsFixed(2)} $currencyCode';
}
