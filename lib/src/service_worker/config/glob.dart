// Port of angular/packages/service-worker/config/src/glob.ts.

const String _questionMark = '[^/]';
const String _wildSingle = '[^/]*';
const String _wildOpen = r'(?:.+\/)?';

/// Converts a glob (`/**/*.js`, `/assets/?.png`) into the source of a
/// regular expression (without `^`/`$` anchors), exactly like Angular so the
/// generated `ngsw.json` patterns are identical.
///
/// * `**` as a whole segment matches any number of segments;
/// * `*` matches within a segment;
/// * `?` matches one character within a segment, or a literal `?` when
///   [literalQuestionMark] is true (used for URLs, where `?` starts the
///   query string);
/// * `.` and `+` are escaped. Other regular expression characters are kept
///   as they are, as in Angular.
String globToRegex(String glob, {bool literalQuestionMark = false}) {
  final segments = glob.split('/');
  final regex = StringBuffer();
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    final hasMore = i < segments.length - 1;
    if (segment == '**') {
      regex.write(hasMore ? _wildOpen : '.*');
    } else {
      regex.write(_escapeSegment(segment, literalQuestionMark));
      if (hasMore) regex.write(r'\/');
    }
  }
  return regex.toString();
}

String _escapeSegment(String segment, bool literalQuestionMark) {
  // Angular applies `.` -> `\.`, `+` -> `\+`, `*` -> `[^/]*` and then `?` in
  // sequence; none of the replacements introduces a character matched by a
  // later one, so a single pass is equivalent.
  final out = StringBuffer();
  for (var i = 0; i < segment.length; i++) {
    final c = segment[i];
    switch (c) {
      case '.':
        out.write(r'\.');
      case '+':
        out.write(r'\+');
      case '*':
        out.write(_wildSingle);
      case '?':
        out.write(literalQuestionMark ? r'\?' : _questionMark);
      default:
        out.write(c);
    }
  }
  return out.toString();
}
