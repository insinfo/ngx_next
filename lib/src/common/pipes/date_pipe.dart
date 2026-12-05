// Port of angular/packages/common/src/pipes/date_pipe.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../i18n/format_date.dart';
import '../i18n/locale_data.dart' show LOCALE_ID;
import '../pipe_transform.dart';
import 'date_pipe_config.dart';
import 'invalid_pipe_argument_error.dart';

// ignore_for_file: constant_identifier_names

/// Optionally-provided default timezone to use for all instances of
/// `DatePipe` (such as `'+0430'`). If the value isn't provided, the
/// `DatePipe` will use the end-user's local system timezone.
///
/// Deprecated: use `DATE_PIPE_DEFAULT_OPTIONS` token to configure DatePipe.
const InjectionToken<String> DATE_PIPE_DEFAULT_TIMEZONE = InjectionToken<String>('DATE_PIPE_DEFAULT_TIMEZONE');

/// DI token that allows to provide default configuration for the `DatePipe`
/// instances in an application. The value is an object which can include
/// the following fields:
/// - `dateFormat`: configures the default date format. If not provided, the
///   `DatePipe` will use the 'mediumDate' as a value.
/// - `timezone`: configures the default timezone. If not provided, the
///   `DatePipe` will use the end-user's local system timezone.
const InjectionToken<DatePipeConfig> DATE_PIPE_DEFAULT_OPTIONS =
    InjectionToken<DatePipeConfig>('DATE_PIPE_DEFAULT_OPTIONS');

/// Formats a date value according to locale rules.
///
/// `DatePipe` is executed only when it detects a pure change to the input
/// value. A pure change is either a change to a primitive input value (such
/// as `String`, `num`, `bool`) or a changed object reference (such as a
/// `DateTime`).
///
/// See [formatDate] for the supported formats. Pre-defined format options:
/// `short`, `medium`, `long`, `full`, `shortDate`, `mediumDate` (default),
/// `longDate`, `fullDate`, `shortTime`, `mediumTime`, `longTime`, `fullTime`.
@Pipe('date')
class DatePipe implements PipeTransform {
  DatePipe()
      : _locale = inject<String>(LOCALE_ID),
        _defaultTimezone = inject<String?>(DATE_PIPE_DEFAULT_TIMEZONE, optional: true),
        _defaultOptions = inject<DatePipeConfig?>(DATE_PIPE_DEFAULT_OPTIONS, optional: true);

  /// Creates the pipe with explicit dependencies (outside DI).
  DatePipe.withConfig(this._locale, [this._defaultTimezone, this._defaultOptions]);

  final String _locale;
  final String? _defaultTimezone;
  final DatePipeConfig? _defaultOptions;

  /// [value] is the date expression: a [DateTime] object, a number
  /// (milliseconds since UTC epoch), or an ISO string.
  /// [format] is the date/time components to include, using predefined
  /// options or a custom format string. When not provided, the `DatePipe`
  /// looks for the value using the `dateFormat` field of the
  /// `DATE_PIPE_DEFAULT_OPTIONS` injection token (and reads the
  /// `DATE_PIPE_DEFAULT_TIMEZONE` injection token as a fallback). If the
  /// token is not configured, the `mediumDate` is used as a value.
  /// [timezone] is a timezone offset (such as `'+0430'`). When not provided,
  /// the pipe uses the `timezone` field of `DATE_PIPE_DEFAULT_OPTIONS` (or
  /// `DATE_PIPE_DEFAULT_TIMEZONE`), or the end-user's local system timezone.
  /// [locale] is a locale code for the locale format rules to use. When not
  /// supplied, uses the value of `LOCALE_ID`, which is `en-US` by default.
  ///
  /// Returns a date string in the desired format, or null when [value] is
  /// null, `''` or `NaN`.
  String? transform(Object? value, [String? format, String? timezone, String? locale]) {
    if (value == null || value == '' || (value is double && value.isNaN)) return null;

    try {
      final f = format ?? _defaultOptions?.dateFormat ?? DEFAULT_DATE_FORMAT;
      final tz = timezone ?? _defaultOptions?.timezone ?? _defaultTimezone;
      return formatDate(value, f, (locale == null || locale.isEmpty) ? _locale : locale, tz);
    } catch (error) {
      // `(error as Error).message`; a RuntimeError's message carries its code.
      throw invalidPipeArgumentError(DatePipe, error.toString());
    }
  }
}
