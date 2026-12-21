import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';

/// Pure, Decimal-exact arithmetic expression evaluator for Mizan's fintech calculator keypad.
///
/// Supports `+`, `-`, `×` (`*`), `÷` (`/`) with standard operator precedence (`×`/`÷` before `+`/`-`),
/// negative leading numbers, Arabic-Indic numerals (`٠-٩`), and safe handling of trailing operators
/// while the user is mid-expression. Never uses floating-point arithmetic.
class AmountExpressionEvaluator {
  const AmountExpressionEvaluator._();

  static const _arabicDigits = {
    '٠': '0',
    '١': '1',
    '٢': '2',
    '٣': '3',
    '٤': '4',
    '٥': '5',
    '٦': '6',
    '٧': '7',
    '٨': '8',
    '٩': '9',
    '٫': '.',
  };

  static String normalize(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      final ch = String.fromCharCode(rune);
      if (_arabicDigits.containsKey(ch)) {
        buf.write(_arabicDigits[ch]);
      } else if (ch == '×' || ch == 'x' || ch == 'X') {
        buf.write('*');
      } else if (ch == '÷') {
        buf.write('/');
      } else if (ch == '−') {
        buf.write('-');
      } else if (ch != ',' && ch != ' ') {
        buf.write(ch);
      }
    }
    return buf.toString();
  }

  /// Returns whether [expr] contains any binary arithmetic operator (`+`, `-`, `×`, `÷`).
  static bool hasOperator(String expr) {
    final s = normalize(expr);
    for (int i = 1; i < s.length; i++) {
      final c = s[i];
      if (c == '+' || c == '-' || c == '*' || c == '/') return true;
    }
    return false;
  }

  /// Evaluates [raw] using exact [Decimal] math.
  /// Returns `null` on empty input, syntax error, or division by zero.
  static Decimal? evaluate(String raw) {
    var s = normalize(raw);
    if (s.isEmpty) return null;

    // Trim any trailing incomplete operator(s) so live preview remains smooth while typing
    while (s.isNotEmpty && _isOp(s[s.length - 1])) {
      s = s.substring(0, s.length - 1);
    }
    if (s.isEmpty) return null;

    // Tokenize into numbers (Decimal) and operators ('+', '-', '*', '/')
    final numbers = <Decimal>[];
    final ops = <String>[];

    int i = 0;
    while (i < s.length) {
      final start = i;
      // Optional unary sign at start or immediately following an operator
      if ((s[i] == '-' || s[i] == '+') && (i == 0 || _isOp(s[i - 1]))) {
        i++;
      }
      final numStart = i;
      var dotCount = 0;
      while (i < s.length && (_isDigit(s[i]) || s[i] == '.')) {
        if (s[i] == '.') {
          dotCount++;
          if (dotCount > 1) return null;
        }
        i++;
      }
      if (i == numStart) return null;

      var numToken = s.substring(start, i);
      if (numToken == '.' || numToken == '-.' || numToken == '+.') return null;
      if (numToken.startsWith('.')) numToken = '0$numToken';
      if (numToken.startsWith('-.')) numToken = '-0${numToken.substring(1)}';
      if (numToken.endsWith('.')) numToken = numToken.substring(0, numToken.length - 1);

      final parsed = Decimal.tryParse(numToken);
      if (parsed == null) return null;
      numbers.add(parsed);

      if (i < s.length) {
        if (!_isOp(s[i])) return null;
        ops.add(s[i]);
        i++;
      }
    }

    if (numbers.isEmpty || numbers.length != ops.length + 1) return null;

    // Pass 1: evaluate '*' and '/' left-to-right
    final addNums = <Decimal>[numbers.first];
    final addOps = <String>[];
    for (int j = 0; j < ops.length; j++) {
      final op = ops[j];
      final rhs = numbers[j + 1];
      if (op == '*') {
        addNums[addNums.length - 1] = (addNums.last * rhs).round(scale: 4);
      } else if (op == '/') {
        if (rhs == Decimal.zero) return null;
        final rational = addNums.last / rhs;
        addNums[addNums.length - 1] = rational.toDecimal(scaleOnInfinitePrecision: 4).round(scale: 4);
      } else {
        addOps.add(op);
        addNums.add(rhs);
      }
    }

    // Pass 2: evaluate '+' and '-' left-to-right
    var result = addNums.first;
    for (int j = 0; j < addOps.length; j++) {
      if (addOps[j] == '+') {
        result = (result + addNums[j + 1]).round(scale: 4);
      } else {
        result = (result - addNums[j + 1]).round(scale: 4);
      }
    }
    return result;
  }

  /// Formats a [Decimal] cleanly without unnecessary trailing fractional zeros
  /// (e.g., `1500.0000` -> `1500`, `1500.50` -> `1500.5`, `1500.25` -> `1500.25`).
  static String formatClean(Decimal value, {int maxDecimals = 2}) {
    final rounded = value.round(scale: maxDecimals);
    var s = rounded.toString();
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    return s == '-0' ? '0' : s;
  }

  static bool _isOp(String ch) => ch == '+' || ch == '-' || ch == '*' || ch == '/';
  static bool _isDigit(String ch) => ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;
}

/// Opens Mizan's custom Fintech Calculator Keypad bottom sheet and returns the final
/// evaluated numeric string (or `null` if dismissed).
Future<String?> showMizanCalculatorSheet(
  BuildContext context, {
  String initialValue = '',
  String? title,
  String? currencyCode,
  bool allowNegative = false,
  bool allowZero = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MizanCalculatorSheet(
      initialValue: initialValue,
      title: title,
      currencyCode: currencyCode,
      allowNegative: allowNegative,
      allowZero: allowZero,
    ),
  );
}

/// Drop-in fintech amount input field that opens Mizan's built-in calculator keypad
/// (`+`, `-`, `×`, `÷`, `00`, `000`, `=`, live result preview) instead of the OS dialer pad.
class MizanAmountField extends StatelessWidget {
  const MizanAmountField({
    super.key,
    required this.controller,
    this.labelText,
    this.hintText,
    this.helperText,
    this.currencyCode,
    this.prefixIcon,
    this.suffixText,
    this.isDense = false,
    this.enabled = true,
    this.allowNegative = false,
    this.allowZero = false,
    this.style,
    this.validator,
    this.onChanged,
  });

  final TextEditingController controller;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final String? currencyCode;
  final Widget? prefixIcon;
  final String? suffixText;
  final bool isDense;
  final bool enabled;
  final bool allowNegative;
  final bool allowZero;
  final TextStyle? style;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;

  Future<void> _openCalculator(BuildContext context) async {
    if (!enabled) return;
    FocusScope.of(context).unfocus();
    final result = await showMizanCalculatorSheet(
      context,
      initialValue: controller.text.trim(),
      title: labelText,
      currencyCode: currencyCode ?? suffixText,
      allowNegative: allowNegative,
      allowZero: allowZero,
    );
    if (result != null) {
      controller.text = result;
      onChanged?.call(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextFormField(
      controller: controller,
      readOnly: true,
      enabled: enabled,
      showCursor: false,
      onTap: () => _openCalculator(context),
      style: style ??
          theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
      decoration: InputDecoration(
        labelText: labelText,
        hintText: hintText,
        helperText: helperText,
        isDense: isDense,
        prefixIcon: prefixIcon,
        suffixText: suffixText,
        suffixIcon: enabled
            ? IconButton(
                tooltip: AppLocalizations.of(context).isArabic ? 'فتح الآلة الحاسبة' : 'Calculator',
                onPressed: () => _openCalculator(context),
                icon: Icon(
                  Icons.calculate_outlined,
                  size: isDense ? 19 : 21,
                  color: theme.colorScheme.primary,
                ),
              )
            : null,
      ),
      validator: validator,
    );
  }
}

class _MizanCalculatorSheet extends StatefulWidget {
  const _MizanCalculatorSheet({
    required this.initialValue,
    this.title,
    this.currencyCode,
    this.allowNegative = false,
    this.allowZero = false,
  });

  final String initialValue;
  final String? title;
  final String? currencyCode;
  final bool allowNegative;
  final bool allowZero;

  @override
  State<_MizanCalculatorSheet> createState() => _MizanCalculatorSheetState();
}

class _MizanCalculatorSheetState extends State<_MizanCalculatorSheet> {
  final _focusNode = FocusNode();
  late String _expr;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final cleaned = AmountExpressionEvaluator.normalize(widget.initialValue);
    _expr = cleaned == '0' || cleaned == '0.00' || cleaned == '0.0000' ? '' : cleaned;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  String get _displayExpr =>
      _expr.replaceAll('*', ' × ').replaceAll('/', ' ÷ ').replaceAll('+', ' + ').replaceAllMapped(
            RegExp(r'(?<=.)-(?=.)'),
            (_) => ' − ',
          );

  Decimal? get _liveResult => AmountExpressionEvaluator.evaluate(_expr);

  String _currentNumberSegment() {
    final idx = _expr.lastIndexOf(RegExp(r'[+\-*/]'));
    return idx < 0 ? _expr : _expr.substring(idx + 1);
  }

  void _appendDigits(String digits) {
    HapticFeedback.selectionClick();
    setState(() {
      _validationError = null;
      final seg = _currentNumberSegment();
      // Prevent excessive leading zeros like "0000" when segment is empty or "0"
      if ((digits == '0' || digits == '00' || digits == '000') &&
          (seg.isEmpty || seg == '0')) {
        if (seg.isEmpty) _expr += '0';
        return;
      }
      if (seg == '0') {
        _expr = '${_expr.substring(0, _expr.length - 1)}$digits';
        return;
      }
      // Limit fractional length to 4 digits
      if (seg.contains('.')) {
        final decPart = seg.split('.').last;
        if (decPart.length >= 4) return;
        final room = 4 - decPart.length;
        _expr += digits.length > room ? digits.substring(0, room) : digits;
        return;
      }
      if (seg.length >= 11) return;
      _expr += digits;
    });
  }

  void _appendDecimalPoint() {
    HapticFeedback.selectionClick();
    setState(() {
      _validationError = null;
      final seg = _currentNumberSegment();
      if (seg.contains('.')) return;
      if (seg.isEmpty) {
        _expr += '0.';
      } else {
        _expr += '.';
      }
    });
  }

  void _appendOperator(String op) {
    HapticFeedback.selectionClick();
    setState(() {
      _validationError = null;
      if (_expr.isEmpty) {
        if (op == '-' && widget.allowNegative) {
          _expr = '-';
        }
        return;
      }
      final last = _expr[_expr.length - 1];
      if (last == '+' || last == '-' || last == '*' || last == '/') {
        // Replace trailing operator cleanly instead of stacking "++"
        if (_expr.length == 1 && last == '-') return;
        _expr = '${_expr.substring(0, _expr.length - 1)}$op';
        return;
      }
      if (last == '.') {
        _expr = _expr.substring(0, _expr.length - 1);
      }
      _expr += op;
    });
  }

  void _backspace() {
    HapticFeedback.selectionClick();
    if (_expr.isEmpty) return;
    setState(() {
      _validationError = null;
      _expr = _expr.substring(0, _expr.length - 1);
    });
  }

  void _clear() {
    HapticFeedback.lightImpact();
    setState(() {
      _validationError = null;
      _expr = '';
    });
  }

  void _evaluateInPlace() {
    HapticFeedback.mediumImpact();
    final res = _liveResult;
    if (res == null) {
      setState(() {
        _validationError = AppLocalizations.of(context).isArabic
            ? 'العملية الحسابية غير صالحة'
            : 'Invalid expression';
      });
      return;
    }
    setState(() {
      _validationError = null;
      _expr = AmountExpressionEvaluator.formatClean(res);
    });
  }

  void _confirm() {
    final l10n = AppLocalizations.of(context);
    if (_expr.trim().isEmpty) {
      if (widget.allowZero) {
        Navigator.of(context).pop('0');
      } else {
        Navigator.of(context).pop('');
      }
      return;
    }
    final res = _liveResult;
    if (res == null) {
      setState(() {
        _validationError = l10n.isArabic
            ? 'تحقق من العملية الحسابية (لا يمكن القسمة على صفر)'
            : 'Invalid calculation (cannot divide by zero)';
      });
      return;
    }
    if (!widget.allowNegative && res < Decimal.zero) {
      setState(() {
        _validationError = l10n.isArabic
            ? 'المبلغ لا يمكن أن يكون سالباً'
            : 'Amount cannot be negative';
      });
      return;
    }
    if (!widget.allowZero && res == Decimal.zero) {
      setState(() {
        _validationError = l10n.isArabic
            ? 'أدخل مبلغاً أكبر من صفر'
            : 'Amount must be greater than zero';
      });
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(AmountExpressionEvaluator.formatClean(res));
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _confirm();
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch == null || ch.isEmpty) return KeyEventResult.ignored;
    if (RegExp(r'^[0-9]$').hasMatch(ch)) {
      _appendDigits(ch);
      return KeyEventResult.handled;
    }
    if (ch == '.') {
      _appendDecimalPoint();
      return KeyEventResult.handled;
    }
    if (ch == '+' || ch == '-' || ch == '*' || ch == '/') {
      _appendOperator(ch);
      return KeyEventResult.handled;
    }
    if (ch == '=') {
      _evaluateInPlace();
      return KeyEventResult.handled;
    }
    if (ch == 'c' || ch == 'C') {
      _clear();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final res = _liveResult;
    final hasOp = AmountExpressionEvaluator.hasOperator(_expr);
    final formattedRes = res != null ? AmountExpressionEvaluator.formatClean(res) : '0';
    final currencySuffix =
        widget.currencyCode != null && widget.currencyCode!.isNotEmpty ? ' ${widget.currencyCode}' : '';

    final sheetBg = isDark ? const Color(0xFF0E1726) : const Color(0xFFF8FAFC);
    final displayBg = isDark ? const Color(0xFF152236) : Colors.white;
    final numKeyBg = isDark ? const Color(0xFF1A2942) : Colors.white;
    final numKeyFg = isDark ? Colors.white : const Color(0xFF0F172A);
    final opKeyBg = isDark
        ? AppColors.primary.withValues(alpha: 0.24)
        : AppColors.primary.withValues(alpha: 0.12);
    final opKeyFg = isDark ? const Color(0xFF5EEAD4) : AppColors.primary;
    final quickZeroBg = isDark
        ? const Color(0xFF0284C7).withValues(alpha: 0.22)
        : const Color(0xFF0284C7).withValues(alpha: 0.11);
    final quickZeroFg = isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1);

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKey,
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(
                top: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.6),
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
                  blurRadius: 24,
                  offset: const Offset(0, -6),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Handle pill + Title + Close
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.calculate_rounded, size: 19, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title?.isNotEmpty == true
                            ? widget.title!
                            : (l10n.isArabic ? 'إدخال المبلغ والحاسبة' : 'Amount & Calculator'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Calculator Live Display Panel
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: displayBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: (_validationError != null
                              ? AppColors.expense
                              : theme.colorScheme.primary)
                          .withValues(alpha: 0.32),
                      width: 1.2,
                    ),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Expression line (e.g. 500 + 250 × 2)
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 120),
                          child: Text(
                            _expr.isEmpty ? '0' : _displayExpr,
                            key: ValueKey(_expr),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: (hasOp
                                    ? theme.textTheme.titleMedium?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      )
                                    : theme.textTheme.headlineMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: numKeyFg,
                                      ))
                                ?.copyWith(
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (hasOp) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                '= ',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  '$formattedRes$currencySuffix',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.headlineMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: theme.colorScheme.primary,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ] else if (currencySuffix.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.currencyCode!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                if (_validationError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _validationError!,
                    style: const TextStyle(
                      color: AppColors.expense,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // 5x4 Fintech Calculator Keypad (always LTR for natural calculator layout)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(
                    children: [
                      _CalcRow(
                        children: [
                          _CalcKey(
                            label: 'C',
                            bg: AppColors.expense.withValues(alpha: isDark ? 0.22 : 0.12),
                            fg: AppColors.expense,
                            onTap: _clear,
                          ),
                          _CalcKey(
                            icon: Icons.backspace_outlined,
                            bg: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                            fg: numKeyFg,
                            onTap: _backspace,
                            onLongPress: _clear,
                          ),
                          _CalcKey(
                            label: '000',
                            bg: quickZeroBg,
                            fg: quickZeroFg,
                            fontSize: 17,
                            onTap: () => _appendDigits('000'),
                          ),
                          _CalcKey(
                            label: '÷',
                            bg: opKeyBg,
                            fg: opKeyFg,
                            fontSize: 24,
                            onTap: () => _appendOperator('/'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _CalcRow(
                        children: [
                          _CalcKey(label: '7', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('7')),
                          _CalcKey(label: '8', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('8')),
                          _CalcKey(label: '9', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('9')),
                          _CalcKey(
                            label: '×',
                            bg: opKeyBg,
                            fg: opKeyFg,
                            fontSize: 24,
                            onTap: () => _appendOperator('*'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _CalcRow(
                        children: [
                          _CalcKey(label: '4', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('4')),
                          _CalcKey(label: '5', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('5')),
                          _CalcKey(label: '6', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('6')),
                          _CalcKey(
                            label: '−',
                            bg: opKeyBg,
                            fg: opKeyFg,
                            fontSize: 24,
                            onTap: () => _appendOperator('-'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _CalcRow(
                        children: [
                          _CalcKey(label: '1', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('1')),
                          _CalcKey(label: '2', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('2')),
                          _CalcKey(label: '3', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('3')),
                          _CalcKey(
                            label: '+',
                            bg: opKeyBg,
                            fg: opKeyFg,
                            fontSize: 24,
                            onTap: () => _appendOperator('+'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _CalcRow(
                        children: [
                          _CalcKey(
                            label: '.',
                            bg: numKeyBg,
                            fg: numKeyFg,
                            fontSize: 24,
                            onTap: _appendDecimalPoint,
                          ),
                          _CalcKey(label: '0', bg: numKeyBg, fg: numKeyFg, onTap: () => _appendDigits('0')),
                          _CalcKey(
                            label: '00',
                            bg: quickZeroBg,
                            fg: quickZeroFg,
                            fontSize: 18,
                            onTap: () => _appendDigits('00'),
                          ),
                          _CalcKey(
                            label: '=',
                            bg: const Color(0xFF0F766E),
                            fg: Colors.white,
                            fontSize: 24,
                            onTap: _evaluateInPlace,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Primary Confirm CTA Button (evaluates automatically even without pressing =)
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _confirm,
                    icon: const Icon(Icons.check_rounded, size: 22),
                    label: Text(
                      l10n.isArabic
                          ? (_expr.isEmpty
                              ? 'تأكيد'
                              : 'تأكيد المبلغ ($formattedRes$currencySuffix)')
                          : (_expr.isEmpty
                              ? 'Confirm'
                              : 'Confirm ($formattedRes$currencySuffix)'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CalcRow extends StatelessWidget {
  const _CalcRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}

class _CalcKey extends StatelessWidget {
  const _CalcKey({
    this.label,
    this.icon,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.onLongPress,
    this.fontSize = 20,
  });

  final String? label;
  final IconData? icon;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      elevation: isDark ? 0 : 0.8,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          height: 52,
          child: Center(
            child: icon != null
                ? Icon(icon, color: fg, size: 22)
                : Text(
                    label ?? '',
                    style: TextStyle(
                      color: fg,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
