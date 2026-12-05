// Port of angular/packages/common/src/i18n/format_number.ts.
//
// Angular rounds on the decimal digits of `String(Math.abs(value))` (not with
// binary floating point), so the same is done here using the exact JS
// number-to-string conversion ([jsNumberToString]).
import '../errors.dart';
import '../util/js.dart';
import 'locale_data_api.dart';

// ignore_for_file: non_constant_identifier_names

/// `NUMBER_FORMAT_REGEXP`: `{minIntegerDigits}.{minFractionDigits}-{maxFractionDigits}`.
final RegExp NUMBER_FORMAT_REGEXP = RegExp(r'^(\d+)?\.((\d+)(-(\d+))?)?$');

const int _maxDigits = 22;
const String _decimalSep = '.';
const String _zeroChar = '0';
const String _patternSep = ';';
const String _groupSep = ',';
const String _digitChar = '#';
const String _currencyChar = '¤';
const String _percentChar = '%';

// Prevent DoS via resource exhaustion by capping the maximum padding iterations
const int _maxAllowedDigits = 100;

String _formatNumberToLocaleString(
  num value,
  _ParsedNumberFormat pattern,
  String locale,
  int groupSymbol,
  int decimalSymbol, [
  String? digitsInfo,
  bool isPercent = false,
]) {
  var formattedText = '';
  var isZero = false;

  if (!value.isFinite) {
    // `Number.isNaN` (not `!isFinite`) so NaN uses the locale NaN symbol, not Infinity.
    formattedText = getLocaleNumberSymbol(locale, value.isNaN ? NumberSymbol.nan : NumberSymbol.infinity);
  } else {
    var parsedNumber = _parseNumber(value);

    if (isPercent) parsedNumber = _toPercent(parsedNumber);

    var minInt = pattern.minInt;
    var minFraction = pattern.minFrac;
    var maxFraction = pattern.maxFrac;

    if (digitsInfo != null && digitsInfo.isNotEmpty) {
      final parts = NUMBER_FORMAT_REGEXP.firstMatch(digitsInfo);
      if (parts == null) {
        throw RuntimeError(RuntimeErrorCode.invalidDigitInfo, '$digitsInfo is not a valid digit info');
      }
      final minIntPart = parts[1];
      final minFractionPart = parts[3];
      final maxFractionPart = parts[5];
      if (minIntPart != null) minInt = parseIntAutoRadix(minIntPart);
      if (minFractionPart != null) minFraction = parseIntAutoRadix(minFractionPart);
      if (maxFractionPart != null) {
        maxFraction = parseIntAutoRadix(maxFractionPart);
      } else if (minFractionPart != null && minFraction > maxFraction) {
        maxFraction = minFraction;
      }

      if (minInt > _maxAllowedDigits || minFraction > _maxAllowedDigits || maxFraction > _maxAllowedDigits) {
        throw RuntimeError(RuntimeErrorCode.invalidDigitInfo,
            '$digitsInfo is not a valid digit info. Exceeded maximum limits of $_maxAllowedDigits digits.');
      }
    }

    _roundNumber(parsedNumber, minFraction, maxFraction);

    var digits = parsedNumber.digits;
    var integerLen = parsedNumber.integerLen;
    final exponent = parsedNumber.exponent;
    List<int> decimals;
    isZero = digits.every((d) => d == 0);

    // pad zeros for small numbers
    if (integerLen < minInt) {
      digits.insertAll(0, List<int>.filled(minInt - integerLen, 0));
      integerLen = minInt;
    }

    // pad zeros for small numbers
    if (integerLen < 0) {
      digits.insertAll(0, List<int>.filled(-integerLen, 0));
      integerLen = 0;
    }

    // extract decimals digits
    if (integerLen > 0) {
      if (integerLen < digits.length) {
        decimals = digits.sublist(integerLen);
        digits.length = integerLen;
      } else {
        decimals = const [];
      }
    } else {
      decimals = digits;
      digits = [0];
    }

    // format the integer digits with grouping separators
    final groups = <String>[];
    var end = digits.length;
    if (end >= pattern.lgSize) {
      // `digits.splice(-lgSize)`: with lgSize 0, `-0` splices everything.
      final start = pattern.lgSize == 0 ? 0 : end - pattern.lgSize;
      groups.add(_join(digits, start, end));
      end = start;
    }

    while (end > pattern.gSize) {
      final start = pattern.gSize == 0 ? 0 : end - pattern.gSize;
      groups.add(_join(digits, start, end));
      end = start;
    }

    if (end > 0) groups.add(_join(digits, 0, end));

    final groupSeparator = getLocaleNumberSymbol(locale, groupSymbol);
    final sb = StringBuffer();
    for (var i = groups.length - 1; i >= 0; i--) {
      sb.write(groups[i]);
      if (i > 0) sb.write(groupSeparator);
    }

    // append the decimal digits
    if (decimals.isNotEmpty) {
      sb
        ..write(getLocaleNumberSymbol(locale, decimalSymbol))
        ..write(_join(decimals, 0, decimals.length));
    }

    if (exponent != 0) {
      sb
        ..write(getLocaleNumberSymbol(locale, NumberSymbol.exponential))
        ..write('+')
        ..write(exponent);
    }
    formattedText = sb.toString();
  }

  if (value < 0 && !isZero) {
    formattedText = pattern.negPre + formattedText + pattern.negSuf;
  } else {
    formattedText = pattern.posPre + formattedText + pattern.posSuf;
  }

  return formattedText;
}

String _join(List<int> digits, int start, int end) {
  final codes = List<int>.generate(end - start, (i) => 0x30 + digits[start + i]);
  return String.fromCharCodes(codes);
}

/// Formats a number as currency using locale rules (Angular's
/// `formatCurrency`).
///
/// [currency] is the string to display (symbol, code or custom text),
/// [currencyCode] the ISO 4217 code used to determine the default number of
/// fraction digits.
String formatCurrency(num value, String locale, String currency, [String? currencyCode, String? digitsInfo]) {
  final format = getLocaleNumberFormat(locale, NumberFormatStyle.currency);
  final pattern = _parseNumberFormat(format, getLocaleNumberSymbol(locale, NumberSymbol.minusSign));

  // `getNumberOfCurrencyDigits(currencyCode!)` (undefined code -> default 2).
  pattern.minFrac = getNumberOfCurrencyDigits(currencyCode ?? 'undefined');
  pattern.maxFrac = pattern.minFrac;

  final res = _formatNumberToLocaleString(
      value, pattern, locale, NumberSymbol.currencyGroup, NumberSymbol.currencyDecimal, digitsInfo);
  return jsTrim(jsReplaceFirst(res, _currencyChar, currency)
      // if we have 2 time the currency character, the second one is ignored
      .replaceFirst(_currencyChar, ''));
  // (trim: if there is a spacing between currency character and the value
  // and the currency character is suppressed by passing an empty string, the
  // spacing character would remain as part of the string.)
}

/// Formats a number as a percentage according to locale rules (Angular's
/// `formatPercent`).
String formatPercent(num value, String locale, [String? digitsInfo]) {
  final format = getLocaleNumberFormat(locale, NumberFormatStyle.percent);
  final pattern = _parseNumberFormat(format, getLocaleNumberSymbol(locale, NumberSymbol.minusSign));
  final res =
      _formatNumberToLocaleString(value, pattern, locale, NumberSymbol.group, NumberSymbol.decimal, digitsInfo, true);
  return res.replaceAll(_percentChar, getLocaleNumberSymbol(locale, NumberSymbol.percentSign));
}

/// Formats a number as text, with group sizing, separator, and other
/// parameters based on the locale (Angular's `formatNumber`).
///
/// [digitsInfo] is `{minIntegerDigits}.{minFractionDigits}-{maxFractionDigits}`.
String formatNumber(num value, String locale, [String? digitsInfo]) {
  final format = getLocaleNumberFormat(locale, NumberFormatStyle.decimal);
  final pattern = _parseNumberFormat(format, getLocaleNumberSymbol(locale, NumberSymbol.minusSign));
  return _formatNumberToLocaleString(value, pattern, locale, NumberSymbol.group, NumberSymbol.decimal, digitsInfo);
}

final class _ParsedNumberFormat {
  _ParsedNumberFormat(this.minInt, this.minFrac, this.maxFrac, this.posPre, this.posSuf, this.negPre, this.negSuf,
      this.gSize, this.lgSize);

  int minInt;
  // the minimum number of digits required in the fraction part of the number
  int minFrac;
  // the maximum number of digits required in the fraction part of the number
  int maxFrac;
  // the prefix for a positive number
  String posPre;
  // the suffix for a positive number
  String posSuf;
  // the prefix for a negative number (e.g. `-` or `(`))
  String negPre;
  // the suffix for a negative number (e.g. `)`)
  String negSuf;
  // number of digits in each group of separated digits
  int gSize;
  // number of digits in the last group of digits before the decimal separator
  int lgSize;

  _ParsedNumberFormat copy() =>
      _ParsedNumberFormat(minInt, minFrac, maxFrac, posPre, posSuf, negPre, negSuf, gSize, lgSize);
}

// Parsing a pattern is pure; results are memoized per (format, minusSign) and
// copied because formatCurrency mutates them.
final Map<String, _ParsedNumberFormat> _patternCache = <String, _ParsedNumberFormat>{};

_ParsedNumberFormat _parseNumberFormat(String format, [String minusSign = '-']) {
  final key = '$minusSign\u0000$format';
  final cached = _patternCache[key];
  if (cached != null) return cached.copy();
  final p = _parseNumberFormatUncached(format, minusSign);
  if (_patternCache.length < 256) _patternCache[key] = p.copy();
  return p;
}

final RegExp _quotes = RegExp("'");

_ParsedNumberFormat _parseNumberFormatUncached(String format, String minusSign) {
  final p = _ParsedNumberFormat(1, 0, 0, '', '', '', '', 0, 0);

  final patternParts = format.split(_patternSep);
  final positive = patternParts[0];
  final negative = patternParts.length > 1 ? patternParts[1] : null;

  final List<String> positiveParts;
  if (positive.contains(_decimalSep)) {
    positiveParts = positive.split(_decimalSep);
  } else {
    final lastZero = positive.lastIndexOf(_zeroChar) + 1;
    positiveParts = [positive.substring(0, lastZero), positive.substring(lastZero)];
  }
  final integer = positiveParts[0];
  final fraction = positiveParts.length > 1 ? positiveParts[1] : '';

  // `integer.substring(0, integer.indexOf('#'))` (JS substring clamps -1 to 0).
  final hashIdx = integer.indexOf(_digitChar);
  p.posPre = hashIdx <= 0 ? '' : integer.substring(0, hashIdx);

  for (var i = 0; i < fraction.length; i++) {
    final ch = fraction[i];
    if (ch == _zeroChar) {
      p.minFrac = p.maxFrac = i + 1;
    } else if (ch == _digitChar) {
      p.maxFrac = i + 1;
    } else {
      p.posSuf += ch;
    }
  }

  final groups = integer.split(_groupSep);
  final g1 = groups.length > 1 ? groups[1] : '';
  final g2 = groups.length > 2 ? groups[2] : '';
  p.gSize = g1.isNotEmpty ? g1.length : 0;
  p.lgSize = (g2.isNotEmpty || g1.isNotEmpty) ? (g2.isNotEmpty ? g2 : g1).length : 0;

  if (negative != null && negative.isNotEmpty) {
    final trunkLen = positive.length - p.posPre.length - p.posSuf.length;
    final pos = negative.indexOf(_digitChar);

    // JS `substring(0, -1)` is '' and `slice(-1 + trunkLen)` counts from the end
    // when negative.
    p.negPre = (pos <= 0 ? '' : negative.substring(0, pos)).replaceAll(_quotes, '');
    p.negSuf = _jsSlice(negative, pos + trunkLen).replaceAll(_quotes, '');
  } else {
    p.negPre = minusSign + p.posPre;
    p.negSuf = p.posSuf;
  }

  return p;
}

String _jsSlice(String s, int start) {
  final (from, to) = jsSliceRange(s.length, start, null);
  return s.substring(from, to);
}

final class _ParsedNumber {
  _ParsedNumber(this.digits, this.exponent, this.integerLen);

  // an array of digits containing leading zeros as necessary
  List<int> digits;
  // the exponent for numbers that would need more than `MAX_DIGITS` digits in `d`
  int exponent;
  // the number of the digits in `d` that are to the left of the decimal point
  int integerLen;
}

// Transforms a parsed number into a percentage by multiplying it by 100
_ParsedNumber _toPercent(_ParsedNumber parsedNumber) {
  // if the number is 0, don't do anything
  if (parsedNumber.digits[0] == 0) return parsedNumber;

  // Getting the current number of decimals
  final fractionLen = parsedNumber.digits.length - parsedNumber.integerLen;
  if (parsedNumber.exponent != 0) {
    parsedNumber.exponent += 2;
  } else {
    if (fractionLen == 0) {
      parsedNumber.digits.addAll(const [0, 0]);
    } else if (fractionLen == 1) {
      parsedNumber.digits.add(0);
    }
    parsedNumber.integerLen += 2;
  }

  return parsedNumber;
}

/// Parses a number. Significant bits of this parse algorithm came from
/// https://github.com/MikeMcl/big.js/
_ParsedNumber _parseNumber(num value) {
  var numStr = jsNumberToString(value.abs());
  var exponent = 0;
  List<int> digits;
  var integerLen = numStr.indexOf(_decimalSep);
  int i;
  int zeros;

  // Decimal point?
  if (integerLen > -1) numStr = numStr.replaceFirst(_decimalSep, '');

  // Exponential form?
  i = numStr.indexOf('e');
  if (i < 0) i = numStr.indexOf('E');
  if (i > 0) {
    // Work out the exponent.
    if (integerLen < 0) integerLen = i;
    integerLen += int.parse(numStr.substring(i + 1));
    numStr = numStr.substring(0, i);
  } else if (integerLen < 0) {
    // There was no decimal point or exponent so it is an integer.
    integerLen = numStr.length;
  }

  // Count the number of leading zeros.
  for (i = 0; i < numStr.length && numStr[i] == _zeroChar; i++) {
    /* empty */
  }

  if (i == (zeros = numStr.length)) {
    // The digits are all zero.
    digits = [0];
    integerLen = 1;
  } else {
    // Count the number of trailing zeros
    zeros--;
    while (numStr[zeros] == _zeroChar) {
      zeros--;
    }

    // Trailing zeros are insignificant so ignore them
    integerLen -= i;
    digits = <int>[];
    // Convert string to array of digits without leading/trailing zeros.
    for (; i <= zeros; i++) {
      digits.add(numStr.codeUnitAt(i) - 0x30);
    }
  }

  // If the number overflows the maximum allowed digits then use an exponent.
  if (integerLen > _maxDigits) {
    if (digits.length > _maxDigits - 1) digits.length = _maxDigits - 1;
    exponent = integerLen - 1;
    integerLen = 1;
  }

  return _ParsedNumber(digits, exponent, integerLen);
}

/// Round the parsed number to the specified number of decimal places.
/// This function changes the parsedNumber in-place.
void _roundNumber(_ParsedNumber parsedNumber, int minFrac, int maxFrac) {
  if (minFrac > maxFrac) {
    throw RuntimeError(RuntimeErrorCode.invalidNumberOfDigitsAfterFraction,
        'The minimum number of digits after fraction ($minFrac) is higher than the maximum ($maxFrac).');
  }

  final digits = parsedNumber.digits;
  var fractionLen = digits.length - parsedNumber.integerLen;
  final fractionSize = _min(_max(minFrac, fractionLen), maxFrac);

  // The index of the digit to where rounding is to occur
  var roundAt = fractionSize + parsedNumber.integerLen;
  // `digits[roundAt]` (undefined when out of range, which compares false).
  final digit = roundAt >= 0 && roundAt < digits.length ? digits[roundAt] : -1;

  if (roundAt > 0) {
    // Drop fractional digits beyond `roundAt`
    final keep = _max(parsedNumber.integerLen, roundAt);
    if (keep < digits.length) digits.length = keep;

    // Set non-fractional digits beyond `roundAt` to 0
    for (var j = roundAt; j < digits.length; j++) {
      digits[j] = 0;
    }
  } else {
    // We rounded to zero so reset the parsedNumber
    fractionLen = _max(0, fractionLen);
    parsedNumber.integerLen = 1;
    roundAt = fractionSize + 1;
    final len = _max(1, roundAt);
    if (digits.length > len) {
      digits.length = len;
    } else {
      while (digits.length < len) {
        digits.add(0);
      }
    }
    digits[0] = 0;
    for (var i = 1; i < roundAt; i++) {
      digits[i] = 0;
    }
  }

  if (digit >= 5) {
    if (roundAt - 1 < 0) {
      for (var k = 0; k > roundAt; k--) {
        digits.insert(0, 0);
        parsedNumber.integerLen++;
      }
      digits.insert(0, 1);
      parsedNumber.integerLen++;
    } else {
      digits[roundAt - 1]++;
    }
  }

  // Pad out with zeros to get the required fraction length
  for (; fractionLen < _max(0, fractionSize); fractionLen++) {
    digits.add(0);
  }

  var dropTrailingZeros = fractionSize != 0;
  // Minimal length = nb of decimals required + current nb of integers
  // Any number besides that is optional and can be removed if it's a trailing 0
  final minLen = minFrac + parsedNumber.integerLen;
  // Do any carrying, e.g. a digit was rounded up to 10
  var carry = 0;
  for (var i = digits.length - 1; i >= 0; i--) {
    final d = digits[i] + carry;
    digits[i] = d < 10 ? d : d - 10; // d % 10
    if (dropTrailingZeros) {
      // Do not keep meaningless fractional trailing zeros (e.g. 15.52000 --> 15.52)
      if (digits[i] == 0 && i >= minLen) {
        digits.removeLast();
      } else {
        dropTrailingZeros = false;
      }
    }
    carry = d >= 10 ? 1 : 0; // Math.floor(d / 10);
  }
  if (carry != 0) {
    digits.insert(0, carry);
    if (parsedNumber.exponent != 0) {
      // In exponential notation the mantissa has a single integer digit. A
      // carry out of it (e.g. 9.99E+22 rounded to 10.0E+22) is folded into the
      // exponent (1.00E+23) instead. All digits after the carry are zeros
      // here, so dropping the last one keeps the number of fraction digits
      // unchanged.
      digits.removeLast();
      parsedNumber.exponent++;
    } else {
      parsedNumber.integerLen++;
    }
  }
}

@pragma('vm:prefer-inline')
int _min(int a, int b) => a < b ? a : b;
@pragma('vm:prefer-inline')
int _max(int a, int b) => a > b ? a : b;

/// `parseInt(text)` that throws on NaN (Angular's `parseIntAutoRadix`).
int parseIntAutoRadix(String text) {
  final result = jsParseInt(text);
  if (result.isNaN) {
    throw RuntimeError(RuntimeErrorCode.invalidIntegerLiteral, 'Invalid integer literal when parsing $text');
  }
  // Huge literals exceed every digit limit anyway.
  return result is int ? result : (result > 1e9 ? 1 << 30 : result.toInt());
}
