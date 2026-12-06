// Port of angular/packages/common/src/cookie.ts.

/// Returns the value of the cookie [name] in [cookieStr] (a
/// `document.cookie` string), or null when it is not set (Angular's
/// `ɵparseCookieValue`).
///
/// The value is percent-decoded when possible (a malformed encoding keeps
/// the raw value) and surrounding double quotes are stripped.
String? parseCookieValue(String cookieStr, String name) {
  name = Uri.encodeComponent(name);
  for (final cookie in cookieStr.split(';')) {
    final eqIndex = cookie.indexOf('=');
    final cookieName = eqIndex == -1 ? cookie : cookie.substring(0, eqIndex);
    if (cookieName.trim() != name) continue;
    final cookieValue = eqIndex == -1 ? '' : cookie.substring(eqIndex + 1);

    var value = cookieValue;
    if (value.contains('%')) {
      try {
        value = Uri.decodeComponent(cookieValue);
      } on ArgumentError {
        // Malformed percent-encoding: keep the raw value.
      } on FormatException {
        // Malformed UTF-8: keep the raw value.
      }
    }
    if (value.length > 1 && value.startsWith('"') && value.endsWith('"')) {
      value = value.substring(1, value.length - 1);
    }
    return value;
  }
  return null;
}
