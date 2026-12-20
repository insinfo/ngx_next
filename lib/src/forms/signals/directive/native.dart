// Port of angular/packages/forms/signals/src/directive/native.ts and the
// shared helpers of angular/packages/forms/src/directives/native.ts
// (ɵisNativeFormElement, ɵelementAcceptsMinMax, ɵisTextualFormElement,
// ɵsetNativeDomProperty).
//
// Platform-neutral: elements are opaque and only reached through the
// [Renderer] (writes) and [DomEventTarget]/[ElementHandle] (reads). The DOM's
// `valueAsNumber`/`valueAsDate` getters and setters are re-implemented from
// the `value` string following the HTML spec value formats.
import '../../../common/errors.dart' show formatRuntimeError;
import '../../../common/util/console.dart' show consoleWarn;
import '../../../common/util/js.dart' show jsToString;
import '../../../core/render/renderer.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../api/rules/validation/validation_errors.dart';
import '../api/transformed_value.dart';
import '../errors.dart';

export '../../directives/native.dart' show isNativeFormElement, setNativeDomProperty;

/// Static facts about a native form control host (`<input>`, `<select>`,
/// `<textarea>`), read once from its [ElementHandle].
class NativeControlInfo {
  NativeControlInfo._(this.tagName, this.type, this.multiple);

  /// Reads [element]'s tag name, `type` and `multiple`.
  factory NativeControlInfo.of(ElementHandle element) {
    final tag = element.tagName.toUpperCase();
    final multiple = tag == 'SELECT' && element.hasAttribute('multiple');
    final String type;
    switch (tag) {
      case 'INPUT':
        type = _normalizeInputType(element.getAttribute('type'));
      case 'SELECT':
        type = multiple ? 'select-multiple' : 'select-one';
      case 'TEXTAREA':
        type = 'textarea';
      default:
        type = '';
    }
    return NativeControlInfo._(tag, type, multiple);
  }

  /// Upper-case tag name (`'INPUT'`).
  final String tagName;

  /// The control's `type` property (`'text'`, `'checkbox'`, `'select-one'`,
  /// `'textarea'`, ...).
  final String type;

  /// `<select multiple>`.
  final bool multiple;

  bool get isInput => tagName == 'INPUT';
  bool get isSelect => tagName == 'SELECT';
}

const Set<String> _inputTypes = {
  'hidden', 'text', 'search', 'tel', 'url', 'email', 'password', 'date', 'month', 'week', 'time', //
  'datetime-local', 'number', 'range', 'color', 'checkbox', 'radio', 'file', 'submit', 'image', 'reset', 'button',
};

/// The `type` IDL attribute: unknown or missing values are `'text'`.
String _normalizeInputType(String? raw) {
  final t = raw?.trim().toLowerCase();
  return t != null && _inputTypes.contains(t) ? t : 'text';
}

/// `ɵelementAcceptsMinMax`.
bool elementAcceptsMinMax(NativeControlInfo info) =>
    info.isInput && (info.type == 'number' || info.type == 'range' || info.type == 'date' || info.type == 'month');

/// `ɵisTextualFormElement`.
bool isTextualFormElement(NativeControlInfo info) => info.tagName == 'INPUT' || info.tagName == 'TEXTAREA';

/// Input types whose browser validity (`badInput`) must be monitored.
bool inputRequiresValidityTracking(NativeControlInfo info) =>
    info.isInput &&
    (info.type == 'date' ||
        info.type == 'datetime-local' ||
        info.type == 'month' ||
        info.type == 'time' ||
        info.type == 'week');

/// Reads the model value from the control (Angular's `getNativeControlValue`).
/// [target] is the element as seen by an event (its `value`/`checked`).
ParseResult<Object?> getNativeControlValue(
    NativeControlInfo info, DomEventTarget target, Object? Function() currentValue, bool badInput) {
  Object? modelValue;
  if (info.isInput && badInput) return ParseResult<Object?>.error(NativeInputParseError());
  final value = target.value;
  switch (info.type) {
    case 'checkbox':
      return ParseResult<Object?>.value(target.checked);
    case 'number':
    case 'range':
    case 'datetime-local':
      modelValue = currentValue();
      if (modelValue is num || modelValue == null) {
        return ParseResult<Object?>.value(value == '' ? null : valueAsNumber(info.type, value));
      }
    case 'date':
    case 'month':
    case 'time':
    case 'week':
      modelValue = currentValue();
      if (modelValue == null || modelValue is DateTime) {
        return ParseResult<Object?>.value(valueAsDate(info.type, value));
      } else if (modelValue is num) {
        return ParseResult<Object?>.value(valueAsNumber(info.type, value));
      }
  }
  if ((info.isInput && info.type == 'text') || (info.isSelect && !info.multiple)) {
    modelValue ??= currentValue();
    if (modelValue is num || modelValue == null) {
      if (value == '') return const ParseResult<Object?>.value(null);
      final parsed = value.trim().isEmpty ? double.nan : _jsNumber(value);
      if (parsed.isNaN) return ParseResult<Object?>.error(NativeInputParseError());
      return ParseResult<Object?>.value(parsed);
    }
  }
  return ParseResult<Object?>.value(value);
}

/// Writes [value] to the control (Angular's `setNativeControlValue`).
/// [radioValue] is the `value` of a radio input.
void setNativeControlValue(Renderer renderer, Object element, NativeControlInfo info, Object? value,
    {String? radioValue}) {
  switch (info.type) {
    case 'checkbox':
      renderer.setProperty(element, 'checked', value == true);
      return;
    case 'radio':
      renderer.setProperty(element, 'checked', value == radioValue);
      return;
    case 'number':
    case 'range':
    case 'datetime-local':
      if (value is num) {
        _setNumber(renderer, element, info.type, value);
        return;
      } else if (value == null) {
        renderer.setProperty(element, 'value', '');
        return;
      }
    case 'date':
    case 'month':
    case 'time':
    case 'week':
      if (value == null || value is DateTime) {
        renderer.setProperty(element, 'value', value == null ? '' : formatValueAsDate(info.type, value as DateTime));
        return;
      } else if (value is num) {
        _setNumber(renderer, element, info.type, value);
        return;
      }
  }
  if ((info.isInput && info.type == 'text') || (info.isSelect && !info.multiple)) {
    if (value is num) {
      renderer.setProperty(element, 'value', value.isNaN ? '' : jsToString(value));
      return;
    }
    if (value == null) {
      if (ngDevModeEnabled && info.isInput) {
        final name = renderer.elementHandle(element).getAttribute('name') ?? '';
        consoleWarn(formatRuntimeError(
            SignalFormsErrorCode.textInputNullValue,
            'The text input $name received a null value. Text inputs should use empty strings to represent null '
            "values. The input's value will be set to an empty string instead."));
      }
      renderer.setProperty(element, 'value', '');
      return;
    }
  }
  renderer.setProperty(element, 'value', value is String ? value : '${value ?? ''}');
}

void _setNumber(Renderer renderer, Object element, String type, num value) {
  // Non-finite numbers clear the input (writing them throws or warns in
  // browsers).
  renderer.setProperty(element, 'value', value.isFinite ? formatValueAsNumber(type, value) : '');
}

/// JavaScript `Number(string)` for decimal literals (`'0x10'` etc. are not
/// valid user input for these controls).
double _jsNumber(String s) {
  final t = s.trim();
  if (t.isEmpty) return 0;
  if (t == 'Infinity' || t == '+Infinity') return double.infinity;
  if (t == '-Infinity') return double.negativeInfinity;
  final hex = RegExp(r'^0[xX][0-9a-fA-F]+$');
  if (hex.hasMatch(t)) return int.parse(t.substring(2), radix: 16).toDouble();
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$').hasMatch(t)) return double.nan;
  return double.parse(t);
}

final RegExp _dateRe = RegExp(r'^(\d{4,})-(\d{2})-(\d{2})$');
final RegExp _monthRe = RegExp(r'^(\d{4,})-(\d{2})$');
final RegExp _weekRe = RegExp(r'^(\d{4,})-W(\d{2})$');
final RegExp _timeRe = RegExp(r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?$');
final RegExp _dateTimeRe = RegExp(r'^(\d{4,})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?$');

int _ms(String? frac) => frac == null ? 0 : int.parse(frac.padRight(3, '0'));

/// The DOM `valueAsDate` of a `date`/`month`/`time`/`week` input (UTC),
/// or null for an empty or invalid value.
DateTime? valueAsDate(String type, String value) {
  switch (type) {
    case 'date':
      final m = _dateRe.firstMatch(value);
      if (m == null) return null;
      return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    case 'month':
      final m = _monthRe.firstMatch(value);
      if (m == null) return null;
      return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!));
    case 'time':
      final m = _timeRe.firstMatch(value);
      if (m == null) return null;
      return DateTime.utc(1970, 1, 1, int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3] ?? '0'), _ms(m[4]));
    case 'week':
      final m = _weekRe.firstMatch(value);
      if (m == null) return null;
      return _isoWeekStart(int.parse(m[1]!), int.parse(m[2]!));
  }
  return null;
}

/// The DOM `valueAsNumber` of a number-like or date-like input (NaN when
/// empty or invalid). `month` counts months since 1970-01.
double valueAsNumber(String type, String value) {
  switch (type) {
    case 'number':
    case 'range':
      return value.trim().isEmpty ? double.nan : _jsNumber(value);
    case 'month':
      final m = _monthRe.firstMatch(value);
      if (m == null) return double.nan;
      return ((int.parse(m[1]!) - 1970) * 12 + int.parse(m[2]!) - 1).toDouble();
    case 'datetime-local':
      final m = _dateTimeRe.firstMatch(value);
      if (m == null) return double.nan;
      return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!),
              int.parse(m[6] ?? '0'), _ms(m[7]))
          .millisecondsSinceEpoch
          .toDouble();
    default:
      final d = valueAsDate(type, value);
      return d == null ? double.nan : d.millisecondsSinceEpoch.toDouble();
  }
}

String _pad(int v, [int width = 2]) => v.toString().padLeft(width, '0');

/// Formats a date for the `value` of a date-like input (`valueAsDate` setter).
String formatValueAsDate(String type, DateTime date) {
  final d = date.toUtc();
  switch (type) {
    case 'date':
      return '${_pad(d.year, 4)}-${_pad(d.month)}-${_pad(d.day)}';
    case 'month':
      return '${_pad(d.year, 4)}-${_pad(d.month)}';
    case 'time':
      final base = '${_pad(d.hour)}:${_pad(d.minute)}';
      if (d.second == 0 && d.millisecond == 0) return base;
      return d.millisecond == 0 ? '$base:${_pad(d.second)}' : '$base:${_pad(d.second)}.${_pad(d.millisecond, 3)}';
    case 'week':
      final (year, week) = _isoWeek(d);
      return '${_pad(year, 4)}-W${_pad(week)}';
  }
  return '';
}

/// Formats a number for the `value` of an input (`valueAsNumber` setter).
String formatValueAsNumber(String type, num value) {
  switch (type) {
    case 'number':
    case 'range':
      return jsToString(value);
    case 'month':
      final months = value.floor();
      // Floor division: `%` is non-negative for a positive divisor in Dart.
      final year = 1970 + (months - months % 12) ~/ 12;
      return '${_pad(year, 4)}-${_pad(months % 12 + 1)}';
    case 'datetime-local':
      final d = DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true);
      return '${formatValueAsDate('date', d)}T${formatValueAsDate('time', d)}';
    default:
      return formatValueAsDate(type, DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true));
  }
}

DateTime _isoWeekStart(int year, int week) {
  final jan4 = DateTime.utc(year, 1, 4);
  final mondayWeek1 = jan4.subtract(Duration(days: jan4.weekday - 1));
  return mondayWeek1.add(Duration(days: (week - 1) * 7));
}

(int, int) _isoWeek(DateTime d) {
  final thursday = d.add(Duration(days: 4 - d.weekday));
  final jan1 = DateTime.utc(thursday.year, 1, 1);
  return (thursday.year, (thursday.difference(jan1).inDays ~/ 7) + 1);
}

/// Formats a `min`/`max` date for `date`/`month` inputs (Angular's
/// `formatDateForMinMax`).
Object? formatDateForMinMax(String name, Object? value, String type) {
  if (value is DateTime && (name == 'min' || name == 'max') && (type == 'date' || type == 'month')) {
    return formatValueAsDate(type, value);
  }
  return value;
}
