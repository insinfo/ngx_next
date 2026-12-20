// Port of angular/packages/common/src/errors.ts and of core's RuntimeError /
// formatRuntimeError (core/src/errors.ts) for the error codes of `common`.

/// Error codes used by the `common` package (Angular range 2000-2999), plus
/// the core codes raised by the differs (core range).
abstract final class RuntimeErrorCode {
  // NgSwitch errors
  static const int parentNgSwitchNotFound = 2000;
  static const int equalityNgSwitchDifference = 2001;

  // NgIf errors
  static const int ngIfNotATemplateRef = 2020;

  // Pipe errors
  static const int invalidPipeArgument = 2100;

  // NgForOf errors
  static const int ngForMissingDiffer = -2200;

  // I18n errors
  static const int suspiciousDateFormat = 2300;
  static const int unknownDateTypeValue = 2301;
  static const int unexpectedTranslationType = 2302;
  static const int missingExtraLocaleDataForLocale = 2303;
  static const int localeDataUndefined = 2304;
  static const int invalidIntegerLiteral = 2305;
  static const int invalidDigitInfo = 2306;
  static const int invalidNumberOfDigitsAfterFraction = 2307;
  static const int noPluralMessageFound = 2308;
  static const int valueNotANumber = 2309;
  static const int unknownZoneWidth = 2310;
  static const int invalidToDateConversion = 2311;

  // Image directive errors
  static const int unexpectedSrcAttr = 2950;
  static const int unexpectedSrcsetAttr = 2951;
  static const int invalidInput = 2952;
  static const int unexpectedInputChange = 2953;
  static const int requiredInputMissing = 2954;
  static const int lcpImgMissingPriority = 2955;
  static const int priorityImgMissingPreconnectTag = 2956;
  static const int invalidLoaderArguments = 2959;
  static const int oversizedImage = 2960;
  static const int tooManyPreloadedImages = 2961;
  static const int missingBuiltinLoader = 2962;
  static const int missingNecessaryLoader = 2963;
  static const int lcpImgNgsrcModified = 2964;
  static const int oversizedPlaceholder = 2965;
  static const int tooManyPriorityAttributes = 2966;
  static const int placeholderDimensionLimitExceeded = 2967;

  // Dependency injection.
  static const int invalidInjectionToken = -204;

  // Core codes (packages/core/src/errors.ts) used by the ported core pieces.
  static const int invalidI18nStructure = 700;
  static const int missingLocaleData = 701;
  static const int unparsableIcuExpression = 702;
  static const int invalidDifferInput = 900;
  static const int noSupportingDifferFactory = 901;
}

/// Angular's `RuntimeError`: an error carrying an `NG0xxxx` code.
class RuntimeError extends Error {
  RuntimeError(this.code, this.message);

  final int code;
  final String? message;

  @override
  String toString() => formatRuntimeError(code, message);
}

/// Base URL of Angular's error guides (`ERROR_DETAILS_PAGE_BASE_URL`).
const String errorDetailsPageBaseUrl = 'https://angular.dev/errors';

final RegExp _endsWithSeparator = RegExp(r'[.,;!?\n]$');

/// Port of `formatRuntimeError`: negative codes have a guide page, linked
/// from the message.
String formatRuntimeError(int code, String? message) {
  final fullCode = 'NG0${code.abs()}';
  var errorMessage = fullCode;
  if (message != null && message.isNotEmpty) errorMessage += ': $message';
  if (code < 0) {
    final separator = _endsWithSeparator.hasMatch(errorMessage) ? '' : '.';
    errorMessage = '$errorMessage$separator Find more at $errorDetailsPageBaseUrl/$fullCode';
  }
  return errorMessage;
}
