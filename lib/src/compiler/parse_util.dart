// Ported from angular/packages/compiler/src/parse_util.ts
import 'chars.dart' as chars;

class ParseLocation {
  ParseLocation(this.file, this.offset, this.line, this.col);

  final ParseSourceFile file;
  final int offset;
  final int line;
  final int col;

  @override
  String toString() => '${file.url}@$line:$col';

  ParseLocation moveBy(int delta) {
    final source = file.content;
    final len = source.length;
    var offset = this.offset;
    var line = this.line;
    var col = this.col;
    while (offset > 0 && delta < 0) {
      offset--;
      delta++;
      final ch = source.codeUnitAt(offset);
      if (ch == chars.$LF) {
        line--;
        final priorLine = offset - 1 < 0
            ? -1
            : source.substring(0, offset - 1).lastIndexOf('\n');
        col = priorLine > 0 ? offset - priorLine : offset;
      } else {
        col--;
      }
    }
    while (offset < len && delta > 0) {
      final ch = source.codeUnitAt(offset);
      offset++;
      delta--;
      if (ch == chars.$LF) {
        line++;
        col = 0;
      } else {
        col++;
      }
    }
    return ParseLocation(file, offset, line, col);
  }

  /// Returns the source around the location, up to [maxChars] or [maxLines]
  /// on each side of the location.
  ({String before, String after})? getContext(int maxChars, int maxLines) {
    final content = file.content;
    if (content.isEmpty || offset < 0) return null;
    var startOffset = offset;
    if (startOffset > content.length - 1) startOffset = content.length - 1;
    var endOffset = startOffset;
    var ctxChars = 0;
    var ctxLines = 0;
    while (ctxChars < maxChars && startOffset > 0) {
      startOffset--;
      ctxChars++;
      if (content.codeUnitAt(startOffset) == chars.$LF) {
        if (++ctxLines == maxLines) break;
      }
    }
    ctxChars = 0;
    ctxLines = 0;
    while (ctxChars < maxChars && endOffset < content.length - 1) {
      endOffset++;
      ctxChars++;
      if (content.codeUnitAt(endOffset) == chars.$LF) {
        if (++ctxLines == maxLines) break;
      }
    }
    final at = offset > content.length ? content.length : offset;
    return (
      before: content.substring(startOffset, at),
      after: content.substring(at, endOffset + 1),
    );
  }
}

class ParseSourceFile {
  ParseSourceFile(this.content, this.url);

  final String content;
  final String url;
}

class ParseSourceSpan {
  /// Holds information about spans of tokens/nodes captured during lexing and
  /// parsing. [start] skips leading trivia, [fullStart] does not.
  ParseSourceSpan(this.start, this.end, [ParseLocation? fullStart, this.details])
      : fullStart = fullStart ?? start;

  final ParseLocation start;
  final ParseLocation end;
  final ParseLocation fullStart;
  final String? details;

  @override
  String toString() =>
      start.file.content.substring(start.offset, end.offset);
}

enum ParseErrorLevel { WARNING, ERROR }

class ParseError implements Exception {
  ParseError(this.span, this.msg,
      [this.level = ParseErrorLevel.ERROR, this.relatedError]);

  /// Location of the error.
  final ParseSourceSpan span;

  /// Error message.
  final String msg;

  /// Severity level of the error.
  final ParseErrorLevel level;

  /// Error that caused this error to be surfaced, if any.
  final Object? relatedError;

  String contextualMessage() {
    final ctx = span.start.getContext(100, 3);
    return ctx != null
        ? '$msg ("${ctx.before}[${level.name} ->]${ctx.after}")'
        : msg;
  }

  @override
  String toString() {
    final details = span.details != null ? ', ${span.details}' : '';
    return '${contextualMessage()}: ${span.start}$details';
  }
}

String sanitizeIdentifier(String name) =>
    name.replaceAll(RegExp(r'\W'), '_');
