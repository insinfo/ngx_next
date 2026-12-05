// Port of angular/packages/common/http/src/errors.ts. The `RuntimeError`
// class and `formatRuntimeError` are shared with the rest of `common`.
export '../errors.dart' show RuntimeError, formatRuntimeError;

/// Error codes used by the `common/http` package (Angular range 2800-2899).
abstract final class HttpErrorCode {
  static const int missingJsonpModule = -2800;
  static const int notUsingFetchBackendInSsr = 2801;
  static const int headersAlteredByTransferCache = -2802;
  static const int httpOriginMapUsedInClient = 2803;
  static const int httpOriginMapContainsPath = 2804;
  static const int cannotSpecifyBothFromStringAndFromObject = 2805;
  static const int responseIsNotAnArrayBuffer = 2806;
  static const int responseIsNotABlob = 2807;
  static const int responseIsNotAString = 2808;
  static const int unhandledObserveType = 2809;
  static const int jsonpWrongMethod = 2810;
  static const int jsonpWrongResponseType = 2811;
  static const int jsonpHeadersNotSupported = 2812;
  static const int keepaliveNotSupportedWithXhr = 2813;
  static const int cacheNotSupportedWithXhr = 2814;
  static const int priorityNotSupportedWithXhr = 2815;
  static const int modeNotSupportedWithXhr = 2816;
  static const int redirectNotSupportedWithXhr = 2817;
  static const int credentialsNotSupportedWithXhr = 2818;
  static const int withCredentialsOverridesExplicitCredentials = 2819;
  static const int integrityNotSupportedWithXhr = 2820;
  static const int referrerNotSupportedWithXhr = 2821;
  static const int invalidTimeoutValue = 2822;
  static const int referrerPolicyNotSupportedWithXhr = 2823;
  static const int fetchUploadProgressNotSupported = 2824;
  static const int fetchResponseBodyTooLarge = -2825;
  static const int jsonpUnsafeUrl = 2826;

  // platform-server codes (packages/platform-server/src/errors.ts).
  static const int invalidUrl = 5701;
  static const int protocolRelativeUrlNotAllowed = 5702;
  static const int suspiciousUrlChangeOrigin = -5703;

  // core codes (packages/core/src/errors.ts).
  static const int missingInjectionContext = -203;
  static const int resourceCompletedBeforeProducingValue = -991;
  static const int invalidResourceCreationInParams = 992;
}
