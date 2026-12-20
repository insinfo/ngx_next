// WHATWG HTML tokenizer
// (https://html.spec.whatwg.org/multipage/parsing.html#tokenization and
// #preprocessing-the-input-stream), structured after parse5 8.0.1
// (parse5/dist/tokenizer/index.js) and checked against the html5lib-tests
// tree-construction corpus (test/core/sanitization/html5/).
//
// The whole input is available up front (no streaming / script insertion
// points), so character references are resolved directly on the input
// string instead of through a separate state, and runs of plain text are
// emitted as substrings rather than one character at a time.
//
// Like parse5, character tokens are grouped into runs of one of three
// kinds ([HtmlTextKind]) so that the tree builder can treat a run as a whole.
library;

import 'char_refs.dart';
import 'dom.dart';

/// Kinds of character-token runs passed to [HtmlTokenSink.onCharacters].
abstract final class HtmlTextKind {
  /// Only ASCII whitespace (TAB, LF, FF, CR, SPACE).
  static const int whitespace = 0;

  /// Only U+0000 NULL.
  static const int nul = 1;

  /// Anything else.
  static const int other = 2;
}

/// A start or end tag token.
class HtmlTagToken {
  HtmlTagToken(this.isStart);

  final bool isStart;

  /// The ASCII-lower-cased tag name.
  String name = '';

  /// Tag id of [name] (see parser.dart), filled in by the tree builder.
  int id = 0;
  bool selfClosing = false;

  /// Attributes in source order (duplicates already dropped).
  final List<HtmlAttribute> attributes = <HtmlAttribute>[];

  String? getAttribute(String name) {
    for (final a in attributes) {
      if (a.namespaceUri == null && a.localName == name) return a.value;
    }
    return null;
  }
}

/// Receives the tokens of an [HtmlTokenizer].
abstract class HtmlTokenSink {
  void onStartTag(HtmlTagToken token);
  void onEndTag(HtmlTagToken token);
  void onComment(String data);
  void onProcessingInstruction(String target, String data);
  void onDoctype(String? name, String? publicId, String? systemId, bool forceQuirks);

  /// A run of characters of a single [HtmlTextKind].
  void onCharacters(String chars, int kind);
  void onEof();

  /// Whether `<![CDATA[` starts a CDATA section: "there is an adjusted
  /// current node and it is not an element in the HTML namespace".
  bool get cdataAllowed;
}

/// Tokenizer states (https://html.spec.whatwg.org/multipage/parsing.html#tokenization).
abstract final class HtmlTokenizerState {
  static const int data = 0;
  static const int rcdata = 1;
  static const int rawtext = 2;
  static const int scriptData = 3;
  static const int plaintext = 4;
  static const int tagOpen = 5;
  static const int endTagOpen = 6;
  static const int tagName = 7;
  static const int rcdataLessThanSign = 8;
  static const int rcdataEndTagOpen = 9;
  static const int rcdataEndTagName = 10;
  static const int rawtextLessThanSign = 11;
  static const int rawtextEndTagOpen = 12;
  static const int rawtextEndTagName = 13;
  static const int scriptDataLessThanSign = 14;
  static const int scriptDataEndTagOpen = 15;
  static const int scriptDataEndTagName = 16;
  static const int scriptDataEscapeStart = 17;
  static const int scriptDataEscapeStartDash = 18;
  static const int scriptDataEscaped = 19;
  static const int scriptDataEscapedDash = 20;
  static const int scriptDataEscapedDashDash = 21;
  static const int scriptDataEscapedLessThanSign = 22;
  static const int scriptDataEscapedEndTagOpen = 23;
  static const int scriptDataEscapedEndTagName = 24;
  static const int scriptDataDoubleEscapeStart = 25;
  static const int scriptDataDoubleEscaped = 26;
  static const int scriptDataDoubleEscapedDash = 27;
  static const int scriptDataDoubleEscapedDashDash = 28;
  static const int scriptDataDoubleEscapedLessThanSign = 29;
  static const int scriptDataDoubleEscapeEnd = 30;
  static const int beforeAttributeName = 31;
  static const int attributeName = 32;
  static const int afterAttributeName = 33;
  static const int beforeAttributeValue = 34;
  static const int attributeValueDoubleQuoted = 35;
  static const int attributeValueSingleQuoted = 36;
  static const int attributeValueUnquoted = 37;
  static const int afterAttributeValueQuoted = 38;
  static const int selfClosingStartTag = 39;
  static const int bogusComment = 40;
  static const int markupDeclarationOpen = 41;
  static const int commentStart = 42;
  static const int commentStartDash = 43;
  static const int comment = 44;
  static const int commentLessThanSign = 45;
  static const int commentLessThanSignBang = 46;
  static const int commentLessThanSignBangDash = 47;
  static const int commentLessThanSignBangDashDash = 48;
  static const int commentEndDash = 49;
  static const int commentEnd = 50;
  static const int commentEndBang = 51;
  static const int doctype = 52;
  static const int beforeDoctypeName = 53;
  static const int doctypeName = 54;
  static const int afterDoctypeName = 55;
  static const int afterDoctypePublicKeyword = 56;
  static const int beforeDoctypePublicIdentifier = 57;
  static const int doctypePublicIdentifierDoubleQuoted = 58;
  static const int doctypePublicIdentifierSingleQuoted = 59;
  static const int afterDoctypePublicIdentifier = 60;
  static const int betweenDoctypePublicAndSystemIdentifiers = 61;
  static const int afterDoctypeSystemKeyword = 62;
  static const int beforeDoctypeSystemIdentifier = 63;
  static const int doctypeSystemIdentifierDoubleQuoted = 64;
  static const int doctypeSystemIdentifierSingleQuoted = 65;
  static const int afterDoctypeSystemIdentifier = 66;
  static const int bogusDoctype = 67;
  static const int cdataSection = 68;
  static const int cdataSectionBracket = 69;
  static const int cdataSectionEnd = 70;
  static const int processingInstructionOpen = 71;
}

const int _eof = -1;

// Code units.
const int _nul = 0x00;
const int _tab = 0x09;
const int _lf = 0x0A;
const int _ff = 0x0C;
const int _cr = 0x0D;
const int _space = 0x20;
const int _bang = 0x21;
const int _quot = 0x22;
const int _hash = 0x23;
const int _amp = 0x26;
const int _apos = 0x27;
const int _dash = 0x2D;
const int _slash = 0x2F;
const int _semicolon = 0x3B;
const int _lt = 0x3C;
const int _eq = 0x3D;
const int _gt = 0x3E;
const int _question = 0x3F;
const int _rbracket = 0x5D;

const String _replacement = '\u{FFFD}';

@pragma('vm:prefer-inline')
bool _isWs(int c) => c == _space || c == _lf || c == _tab || c == _ff;

@pragma('vm:prefer-inline')
bool _isAlpha(int c) {
  final l = c | 0x20;
  return l >= 0x61 && l <= 0x7A;
}

@pragma('vm:prefer-inline')
bool _isUpper(int c) => c >= 0x41 && c <= 0x5A;

@pragma('vm:prefer-inline')
bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isSpace(int c) => c == _space || c == _tab || c == _lf || c == _ff;

@pragma('vm:prefer-inline')
bool _isAlnum(int c) => _isDigit(c) || _isAlpha(c);

@pragma('vm:prefer-inline')
bool _isHexDigit(int c) {
  final l = c | 0x20;
  return _isDigit(c) || (l >= 0x61 && l <= 0x66);
}

/// Text kind of a single code unit.
@pragma('vm:prefer-inline')
int _kindOf(int c) {
  if (c == _space || c == _lf || c == _tab || c == _ff || c == _cr) return HtmlTextKind.whitespace;
  if (c == _nul) return HtmlTextKind.nul;
  return HtmlTextKind.other;
}

/// "Preprocessing the input stream": normalizes CR LF and lone CR to LF.
String preprocessHtmlInput(String input) {
  if (!input.contains('\r')) return input;
  return input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}

class HtmlTokenizer {
  HtmlTokenizer(String input, this._sink)
      : _s = preprocessHtmlInput(input),
        _len = 0 {
    _len = _s.length;
  }

  final String _s;
  int _len;
  int _pos = 0;
  final HtmlTokenSink _sink;

  /// Current state; the tree builder switches it (RCDATA, RAWTEXT, ...).
  int state = HtmlTokenizerState.data;
  int _returnState = HtmlTokenizerState.data;

  /// Tag name of the last emitted start tag (for "appropriate end tag").
  String? lastStartTagName;

  bool _done = false;

  // Pending character run.
  final StringBuffer _text = StringBuffer();
  int _textKind = -1;

  // Current tag / attribute.
  HtmlTagToken? _tag;
  final StringBuffer _tagName = StringBuffer();
  final StringBuffer _attrName = StringBuffer();
  final StringBuffer _attrValue = StringBuffer();
  bool _hasAttr = false;

  /// The names of the attributes of the current tag, from 16 of them on.
  final Set<String> _attrNames = <String>{};

  // RCDATA/RAWTEXT/script end tag name and script double-escape buffer.
  final StringBuffer _temp = StringBuffer();

  // Current comment.
  final StringBuffer _comment = StringBuffer();

  // Current DOCTYPE.
  StringBuffer? _doctypeName;
  StringBuffer? _publicId;
  StringBuffer? _systemId;
  bool _forceQuirks = false;

  // --------------------------------------------------------------------------
  // Text emission

  void _flushText() {
    if (_textKind >= 0) {
      final kind = _textKind;
      _textKind = -1;
      final s = _text.toString();
      _text.clear();
      _sink.onCharacters(s, kind);
    }
  }

  @pragma('vm:prefer-inline')
  void _appendText(String s, int kind) {
    if (kind != _textKind) {
      _flushText();
      _textKind = kind;
    }
    _text.write(s);
  }

  void _emitCodeUnit(int c) {
    final kind = _kindOf(c);
    if (kind != _textKind) {
      _flushText();
      _textKind = kind;
    }
    _text.writeCharCode(c);
  }

  void _emitCodePoint(int cp) {
    if (cp > 0xFFFF) {
      _appendText(String.fromCharCode(cp), HtmlTextKind.other);
    } else {
      _emitCodeUnit(cp);
    }
  }

  /// Emits `_s[start, end)` (which contains no NULL), split into
  /// whitespace / other runs.
  void _emitRange(int start, int end) {
    var i = start;
    while (i < end) {
      final kind = _kindOf(_s.codeUnitAt(i));
      var j = i + 1;
      while (j < end && _kindOf(_s.codeUnitAt(j)) == kind) {
        j++;
      }
      if (kind != _textKind) {
        _flushText();
        _textKind = kind;
      }
      _text.write(_s.substring(i, j));
      i = j;
    }
  }

  // --------------------------------------------------------------------------
  // Token emission

  void _emitEof() {
    _flushText();
    _done = true;
    _sink.onEof();
  }

  void _startTag(bool isStart) {
    _tag = HtmlTagToken(isStart);
    _tagName.clear();
    _hasAttr = false;
  }

  void _commitAttr() {
    if (!_hasAttr) return;
    _hasAttr = false;
    final name = _attrName.toString();
    final tag = _tag!;
    final attributes = tag.attributes;
    final bool isNew;
    if (attributes.length < 16) {
      isNew = attributes.every((a) => a.localName != name);
    } else {
      if (attributes.length == 16) {
        _attrNames
          ..clear()
          ..addAll(attributes.map((a) => a.localName));
      }
      isNew = _attrNames.add(name);
    }
    // A duplicate one is a parse error, and is dropped.
    if (isNew) attributes.add(HtmlAttribute(name, _attrValue.toString()));
    _attrName.clear();
    _attrValue.clear();
  }

  void _newAttr() {
    _commitAttr();
    _hasAttr = true;
    _attrName.clear();
    _attrValue.clear();
  }

  /// Emits the current tag token; [state] must already be the next state.
  void _emitTag() {
    _commitAttr();
    _flushText();
    final tag = _tag!;
    _tag = null;
    if (tag.name.isEmpty) tag.name = _tagName.toString();
    if (tag.isStart) {
      lastStartTagName = tag.name;
      _sink.onStartTag(tag);
    } else {
      _sink.onEndTag(tag);
    }
  }

  void _emitComment() {
    _flushText();
    final data = _comment.toString();
    _comment.clear();
    _sink.onComment(data);
  }

  void _newDoctype() {
    _doctypeName = null;
    _publicId = null;
    _systemId = null;
    _forceQuirks = false;
  }

  void _emitDoctype() {
    _flushText();
    _sink.onDoctype(_doctypeName?.toString(), _publicId?.toString(), _systemId?.toString(), _forceQuirks);
  }

  // --------------------------------------------------------------------------
  // Helpers

  @pragma('vm:prefer-inline')
  int _peek(int offset) {
    final i = _pos + offset;
    return i < _len ? _s.codeUnitAt(i) : _eof;
  }

  /// Whether `_s` at `_pos` starts with [word] (ASCII case-insensitive when
  /// [word] is lower case and [caseInsensitive]).
  bool _startsWith(String word, bool caseInsensitive) {
    if (_pos + word.length > _len) return false;
    for (var i = 0; i < word.length; i++) {
      var c = _s.codeUnitAt(_pos + i);
      if (caseInsensitive && _isUpper(c)) c += 0x20;
      if (c != word.codeUnitAt(i)) return false;
    }
    return true;
  }

  bool get _isAppropriateEndTag => lastStartTagName != null && _tagName.toString() == lastStartTagName;

  bool get _charRefInAttribute =>
      _returnState == HtmlTokenizerState.attributeValueDoubleQuoted ||
      _returnState == HtmlTokenizerState.attributeValueSingleQuoted ||
      _returnState == HtmlTokenizerState.attributeValueUnquoted;

  void _flushCharRefText(String s) {
    if (_charRefInAttribute) {
      _attrValue.write(s);
    } else {
      _appendText(s, HtmlTextKind.other);
    }
  }

  void _flushCharRefCodePoint(int cp) {
    if (_charRefInAttribute) {
      _attrValue.writeCharCode(cp);
    } else {
      _emitCodePoint(cp);
    }
  }

  /// Character reference state, entered with `_pos` just after `&`.
  /// Consumes the reference (if any) and returns to [_returnState].
  void _characterReference() {
    final c = _peek(0);
    if (_isAlnum(c)) {
      _namedCharacterReference();
    } else if (c == _hash) {
      _numericCharacterReference();
    } else {
      _flushCharRefText('&');
    }
    state = _returnState;
  }

  void _namedCharacterReference() {
    // Longest match: a `name;` match must span the whole alphanumeric run,
    // anything shorter can only be a legacy (semicolon-less) name.
    var end = _pos;
    final limit = _pos + maxNamedReferenceLength + 1 < _len ? _pos + maxNamedReferenceLength + 1 : _len;
    while (end < limit && _isAlnum(_s.codeUnitAt(end))) {
      end++;
    }
    if (end < _len && _s.codeUnitAt(end) == _semicolon && end - _pos <= maxNamedReferenceLength) {
      final value = namedCharacterReference(_s.substring(_pos, end));
      if (value != null) {
        _pos = end + 1;
        _flushCharRefText(value);
        return;
      }
    }
    final runLength = end - _pos;
    for (var n = runLength < maxLegacyNameLength ? runLength : maxLegacyNameLength; n >= 2; n--) {
      final name = _s.substring(_pos, _pos + n);
      if (legacyNamedCharacterReferences.contains(name)) {
        final next = _pos + n < _len ? _s.codeUnitAt(_pos + n) : _eof;
        if (_charRefInAttribute && (next == _eq || _isAlnum(next))) {
          // Historical reasons: not a reference inside attribute values.
          _flushCharRefText('&$name');
        } else {
          _flushCharRefText(namedCharacterReference(name)!);
        }
        _pos += n;
        return;
      }
    }
    // No match: the `&` is literal; the alphanumerics that follow are
    // consumed as ordinary characters by the return state (ambiguous
    // ampersand state).
    _flushCharRefText('&');
  }

  void _numericCharacterReference() {
    // `_pos` is at `#`.
    var p = _pos + 1;
    var hex = false;
    if (p < _len && (_s.codeUnitAt(p) | 0x20) == 0x78) {
      hex = true;
      p++;
    }
    final digitsStart = p;
    var value = 0;
    while (p < _len) {
      final c = _s.codeUnitAt(p);
      if (hex ? _isHexDigit(c) : _isDigit(c)) {
        final d = _isDigit(c) ? c - 0x30 : (c | 0x20) - 0x61 + 10;
        value = value * (hex ? 16 : 10) + d;
        if (value > 0x10FFFF) value = 0x110000;
        p++;
      } else {
        break;
      }
    }
    if (p == digitsStart) {
      // Absence of digits: flush `&#` (and the `x`) as text.
      _flushCharRefText(_s.substring(_pos - 1, p));
      _pos = p;
      return;
    }
    if (p < _len && _s.codeUnitAt(p) == _semicolon) p++;
    _pos = p;
    _flushCharRefCodePoint(numericCharacterReferenceValue(value));
  }

  // --------------------------------------------------------------------------
  // Main loop

  /// Runs the tokenizer to the end of the input.
  void run() {
    while (!_done) {
      _step();
    }
  }

  void _step() {
    final c = _pos < _len ? _s.codeUnitAt(_pos) : _eof;
    switch (state) {
      case HtmlTokenizerState.data:
        _data(c);
      case HtmlTokenizerState.rcdata:
        _rcdata(c);
      case HtmlTokenizerState.rawtext:
        _rawtext(c, HtmlTokenizerState.rawtextLessThanSign);
      case HtmlTokenizerState.scriptData:
        _rawtext(c, HtmlTokenizerState.scriptDataLessThanSign);
      case HtmlTokenizerState.plaintext:
        _rawtext(c, -1);
      case HtmlTokenizerState.tagOpen:
        _tagOpen(c);
      case HtmlTokenizerState.endTagOpen:
        _endTagOpen(c);
      case HtmlTokenizerState.tagName:
        _tagNameState(c);
      case HtmlTokenizerState.rcdataLessThanSign:
        _lessThanSign(c, HtmlTokenizerState.rcdataEndTagOpen, HtmlTokenizerState.rcdata);
      case HtmlTokenizerState.rcdataEndTagOpen:
        _endTagOpenIn(c, HtmlTokenizerState.rcdataEndTagName, HtmlTokenizerState.rcdata);
      case HtmlTokenizerState.rcdataEndTagName:
        _endTagNameIn(c, HtmlTokenizerState.rcdata);
      case HtmlTokenizerState.rawtextLessThanSign:
        _lessThanSign(c, HtmlTokenizerState.rawtextEndTagOpen, HtmlTokenizerState.rawtext);
      case HtmlTokenizerState.rawtextEndTagOpen:
        _endTagOpenIn(c, HtmlTokenizerState.rawtextEndTagName, HtmlTokenizerState.rawtext);
      case HtmlTokenizerState.rawtextEndTagName:
        _endTagNameIn(c, HtmlTokenizerState.rawtext);
      case HtmlTokenizerState.scriptDataLessThanSign:
        _scriptDataLessThanSign(c);
      case HtmlTokenizerState.scriptDataEndTagOpen:
        _endTagOpenIn(c, HtmlTokenizerState.scriptDataEndTagName, HtmlTokenizerState.scriptData);
      case HtmlTokenizerState.scriptDataEndTagName:
        _endTagNameIn(c, HtmlTokenizerState.scriptData);
      case HtmlTokenizerState.scriptDataEscapeStart:
        if (c == _dash) {
          _pos++;
          state = HtmlTokenizerState.scriptDataEscapeStartDash;
          _emitCodeUnit(_dash);
        } else {
          state = HtmlTokenizerState.scriptData;
        }
      case HtmlTokenizerState.scriptDataEscapeStartDash:
        if (c == _dash) {
          _pos++;
          state = HtmlTokenizerState.scriptDataEscapedDashDash;
          _emitCodeUnit(_dash);
        } else {
          state = HtmlTokenizerState.scriptData;
        }
      case HtmlTokenizerState.scriptDataEscaped:
        _scriptDataEscaped(c);
      case HtmlTokenizerState.scriptDataEscapedDash:
        _scriptDataEscapedDash(c);
      case HtmlTokenizerState.scriptDataEscapedDashDash:
        _scriptDataEscapedDashDash(c);
      case HtmlTokenizerState.scriptDataEscapedLessThanSign:
        _scriptDataEscapedLessThanSign(c);
      case HtmlTokenizerState.scriptDataEscapedEndTagOpen:
        _endTagOpenIn(c, HtmlTokenizerState.scriptDataEscapedEndTagName, HtmlTokenizerState.scriptDataEscaped);
      case HtmlTokenizerState.scriptDataEscapedEndTagName:
        _endTagNameIn(c, HtmlTokenizerState.scriptDataEscaped);
      case HtmlTokenizerState.scriptDataDoubleEscapeStart:
        _doubleEscapeBoundary(c, HtmlTokenizerState.scriptDataDoubleEscaped, HtmlTokenizerState.scriptDataEscaped);
      case HtmlTokenizerState.scriptDataDoubleEscaped:
        _scriptDataDoubleEscaped(c);
      case HtmlTokenizerState.scriptDataDoubleEscapedDash:
        _scriptDataDoubleEscapedDash(c);
      case HtmlTokenizerState.scriptDataDoubleEscapedDashDash:
        _scriptDataDoubleEscapedDashDash(c);
      case HtmlTokenizerState.scriptDataDoubleEscapedLessThanSign:
        if (c == _slash) {
          _pos++;
          _temp.clear();
          state = HtmlTokenizerState.scriptDataDoubleEscapeEnd;
          _emitCodeUnit(_slash);
        } else {
          state = HtmlTokenizerState.scriptDataDoubleEscaped;
        }
      case HtmlTokenizerState.scriptDataDoubleEscapeEnd:
        _doubleEscapeBoundary(c, HtmlTokenizerState.scriptDataEscaped, HtmlTokenizerState.scriptDataDoubleEscaped);
      case HtmlTokenizerState.beforeAttributeName:
        _beforeAttributeName(c);
      case HtmlTokenizerState.attributeName:
        _attributeNameState(c);
      case HtmlTokenizerState.afterAttributeName:
        _afterAttributeName(c);
      case HtmlTokenizerState.beforeAttributeValue:
        _beforeAttributeValue(c);
      case HtmlTokenizerState.attributeValueDoubleQuoted:
        _attributeValueQuoted(c, _quot);
      case HtmlTokenizerState.attributeValueSingleQuoted:
        _attributeValueQuoted(c, _apos);
      case HtmlTokenizerState.attributeValueUnquoted:
        _attributeValueUnquoted(c);
      case HtmlTokenizerState.afterAttributeValueQuoted:
        _afterAttributeValueQuoted(c);
      case HtmlTokenizerState.selfClosingStartTag:
        _selfClosingStartTag(c);
      case HtmlTokenizerState.bogusComment:
        _bogusComment(c);
      case HtmlTokenizerState.processingInstructionOpen:
        _processingInstruction();
      case HtmlTokenizerState.markupDeclarationOpen:
        _markupDeclarationOpen();
      case HtmlTokenizerState.commentStart:
        _commentStart(c);
      case HtmlTokenizerState.commentStartDash:
        _commentStartDash(c);
      case HtmlTokenizerState.comment:
        _commentState(c);
      case HtmlTokenizerState.commentLessThanSign:
        if (c == _bang) {
          _pos++;
          _comment.writeCharCode(_bang);
          state = HtmlTokenizerState.commentLessThanSignBang;
        } else if (c == _lt) {
          _pos++;
          _comment.writeCharCode(_lt);
        } else {
          state = HtmlTokenizerState.comment;
        }
      case HtmlTokenizerState.commentLessThanSignBang:
        if (c == _dash) {
          _pos++;
          state = HtmlTokenizerState.commentLessThanSignBangDash;
        } else {
          state = HtmlTokenizerState.comment;
        }
      case HtmlTokenizerState.commentLessThanSignBangDash:
        if (c == _dash) {
          _pos++;
          state = HtmlTokenizerState.commentLessThanSignBangDashDash;
        } else {
          state = HtmlTokenizerState.commentEndDash;
        }
      case HtmlTokenizerState.commentLessThanSignBangDashDash:
        // `>` / EOF are fine, anything else is a nested-comment parse error;
        // either way reconsume in the comment end state.
        state = HtmlTokenizerState.commentEnd;
      case HtmlTokenizerState.commentEndDash:
        _commentEndDash(c);
      case HtmlTokenizerState.commentEnd:
        _commentEnd(c);
      case HtmlTokenizerState.commentEndBang:
        _commentEndBang(c);
      case HtmlTokenizerState.doctype:
        _doctypeState(c);
      case HtmlTokenizerState.beforeDoctypeName:
        _beforeDoctypeName(c);
      case HtmlTokenizerState.doctypeName:
        _doctypeNameState(c);
      case HtmlTokenizerState.afterDoctypeName:
        _afterDoctypeName(c);
      case HtmlTokenizerState.afterDoctypePublicKeyword:
        _afterDoctypeKeyword(c, true);
      case HtmlTokenizerState.beforeDoctypePublicIdentifier:
        _beforeDoctypeIdentifier(c, true);
      case HtmlTokenizerState.doctypePublicIdentifierDoubleQuoted:
        _doctypeIdentifierQuoted(c, _quot, true);
      case HtmlTokenizerState.doctypePublicIdentifierSingleQuoted:
        _doctypeIdentifierQuoted(c, _apos, true);
      case HtmlTokenizerState.afterDoctypePublicIdentifier:
        _afterDoctypePublicIdentifier(c, false);
      case HtmlTokenizerState.betweenDoctypePublicAndSystemIdentifiers:
        _afterDoctypePublicIdentifier(c, true);
      case HtmlTokenizerState.afterDoctypeSystemKeyword:
        _afterDoctypeKeyword(c, false);
      case HtmlTokenizerState.beforeDoctypeSystemIdentifier:
        _beforeDoctypeIdentifier(c, false);
      case HtmlTokenizerState.doctypeSystemIdentifierDoubleQuoted:
        _doctypeIdentifierQuoted(c, _quot, false);
      case HtmlTokenizerState.doctypeSystemIdentifierSingleQuoted:
        _doctypeIdentifierQuoted(c, _apos, false);
      case HtmlTokenizerState.afterDoctypeSystemIdentifier:
        _afterDoctypeSystemIdentifier(c);
      case HtmlTokenizerState.bogusDoctype:
        _bogusDoctype(c);
      case HtmlTokenizerState.cdataSection:
        _cdataSection(c);
      case HtmlTokenizerState.cdataSectionBracket:
        if (c == _rbracket) {
          _pos++;
          state = HtmlTokenizerState.cdataSectionEnd;
        } else {
          _emitCodeUnit(_rbracket);
          state = HtmlTokenizerState.cdataSection;
        }
      case HtmlTokenizerState.cdataSectionEnd:
        if (c == _rbracket) {
          _pos++;
          _emitCodeUnit(_rbracket);
        } else if (c == _gt) {
          _pos++;
          state = HtmlTokenizerState.data;
        } else {
          _appendText(']]', HtmlTextKind.other);
          state = HtmlTokenizerState.cdataSection;
        }
      default:
        throw StateError('Unknown tokenizer state $state');
    }
  }

  // --------------------------------------------------------------------------
  // Data / RCDATA / RAWTEXT / script data / PLAINTEXT

  void _data(int c) {
    switch (c) {
      case _amp:
        _pos++;
        _returnState = HtmlTokenizerState.data;
        _characterReference();
      case _lt:
        _pos++;
        state = HtmlTokenizerState.tagOpen;
      case _nul:
        _pos++;
        _emitCodeUnit(_nul);
      case _eof:
        _emitEof();
      default:
        var j = _pos + 1;
        while (j < _len) {
          final d = _s.codeUnitAt(j);
          if (d == _amp || d == _lt || d == _nul) break;
          j++;
        }
        _emitRange(_pos, j);
        _pos = j;
    }
  }

  void _rcdata(int c) {
    switch (c) {
      case _amp:
        _pos++;
        _returnState = HtmlTokenizerState.rcdata;
        _characterReference();
      case _lt:
        _pos++;
        state = HtmlTokenizerState.rcdataLessThanSign;
      case _nul:
        _pos++;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        var j = _pos + 1;
        while (j < _len) {
          final d = _s.codeUnitAt(j);
          if (d == _amp || d == _lt || d == _nul) break;
          j++;
        }
        _emitRange(_pos, j);
        _pos = j;
    }
  }

  /// RAWTEXT, script data and PLAINTEXT ([lessThanState] < 0).
  void _rawtext(int c, int lessThanState) {
    if (c == _lt && lessThanState >= 0) {
      _pos++;
      state = lessThanState;
    } else if (c == _nul) {
      _pos++;
      _appendText(_replacement, HtmlTextKind.other);
    } else if (c == _eof) {
      _emitEof();
    } else {
      var j = _pos + 1;
      while (j < _len) {
        final d = _s.codeUnitAt(j);
        if ((d == _lt && lessThanState >= 0) || d == _nul) break;
        j++;
      }
      _emitRange(_pos, j);
      _pos = j;
    }
  }

  // --------------------------------------------------------------------------
  // Tags

  void _tagOpen(int c) {
    if (_isAlpha(c)) {
      _startTag(true);
      state = HtmlTokenizerState.tagName;
    } else if (c == _bang) {
      _pos++;
      state = HtmlTokenizerState.markupDeclarationOpen;
    } else if (c == _slash) {
      _pos++;
      state = HtmlTokenizerState.endTagOpen;
    } else if (c == _question) {
      _pos++;
      state = HtmlTokenizerState.processingInstructionOpen;
    } else if (c == _eof) {
      _appendText('<', HtmlTextKind.other);
      _emitEof();
    } else {
      _appendText('<', HtmlTextKind.other);
      state = HtmlTokenizerState.data;
    }
  }

  void _endTagOpen(int c) {
    if (_isAlpha(c)) {
      _startTag(false);
      state = HtmlTokenizerState.tagName;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
    } else if (c == _eof) {
      _appendText('</', HtmlTextKind.other);
      _emitEof();
    } else {
      _comment.clear();
      state = HtmlTokenizerState.bogusComment;
    }
  }

  void _tagNameState(int c) {
    if (_isWs(c)) {
      _pos++;
      state = HtmlTokenizerState.beforeAttributeName;
    } else if (c == _slash) {
      _pos++;
      state = HtmlTokenizerState.selfClosingStartTag;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else if (c == _nul) {
      _pos++;
      _tagName.write(_replacement);
    } else if (c == _eof) {
      _emitEof();
    } else {
      _pos++;
      _tagName.writeCharCode(_isUpper(c) ? c + 0x20 : c);
    }
  }

  void _lessThanSign(int c, int endTagOpenState, int textState) {
    if (c == _slash) {
      _pos++;
      _temp.clear();
      state = endTagOpenState;
    } else {
      _appendText('<', HtmlTextKind.other);
      state = textState;
    }
  }

  void _endTagOpenIn(int c, int endTagNameState, int textState) {
    if (_isAlpha(c)) {
      _startTag(false);
      state = endTagNameState;
    } else {
      _appendText('</', HtmlTextKind.other);
      state = textState;
    }
  }

  void _endTagNameIn(int c, int textState) {
    if (_isWs(c) || c == _slash || c == _gt) {
      if (_isAppropriateEndTag) {
        _pos++;
        if (c == _gt) {
          state = HtmlTokenizerState.data;
          _emitTag();
        } else {
          state = c == _slash ? HtmlTokenizerState.selfClosingStartTag : HtmlTokenizerState.beforeAttributeName;
        }
        return;
      }
    } else if (_isAlpha(c)) {
      _pos++;
      _tagName.writeCharCode(_isUpper(c) ? c + 0x20 : c);
      _temp.writeCharCode(c);
      return;
    }
    _tag = null;
    _appendText('</', HtmlTextKind.other);
    _appendText(_temp.toString(), HtmlTextKind.other);
    state = textState;
  }

  void _scriptDataLessThanSign(int c) {
    if (c == _slash) {
      _pos++;
      _temp.clear();
      state = HtmlTokenizerState.scriptDataEndTagOpen;
    } else if (c == _bang) {
      _pos++;
      state = HtmlTokenizerState.scriptDataEscapeStart;
      _appendText('<!', HtmlTextKind.other);
    } else {
      _appendText('<', HtmlTextKind.other);
      state = HtmlTokenizerState.scriptData;
    }
  }

  void _scriptDataEscaped(int c) {
    switch (c) {
      case _dash:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscapedDash;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscapedLessThanSign;
      case _nul:
        _pos++;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        var j = _pos + 1;
        while (j < _len) {
          final d = _s.codeUnitAt(j);
          if (d == _dash || d == _lt || d == _nul) break;
          j++;
        }
        _emitRange(_pos, j);
        _pos = j;
    }
  }

  void _scriptDataEscapedDash(int c) {
    switch (c) {
      case _dash:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscapedDashDash;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscapedLessThanSign;
      case _nul:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscaped;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscaped;
        _emitCodeUnit(c);
    }
  }

  void _scriptDataEscapedDashDash(int c) {
    switch (c) {
      case _dash:
        _pos++;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscapedLessThanSign;
      case _gt:
        _pos++;
        state = HtmlTokenizerState.scriptData;
        _emitCodeUnit(_gt);
      case _nul:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscaped;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        _pos++;
        state = HtmlTokenizerState.scriptDataEscaped;
        _emitCodeUnit(c);
    }
  }

  void _scriptDataEscapedLessThanSign(int c) {
    if (c == _slash) {
      _pos++;
      _temp.clear();
      state = HtmlTokenizerState.scriptDataEscapedEndTagOpen;
    } else if (_isAlpha(c)) {
      _temp.clear();
      _appendText('<', HtmlTextKind.other);
      state = HtmlTokenizerState.scriptDataDoubleEscapeStart;
    } else {
      _appendText('<', HtmlTextKind.other);
      state = HtmlTokenizerState.scriptDataEscaped;
    }
  }

  /// Script data double escape start / end states.
  void _doubleEscapeBoundary(int c, int stateIfScript, int otherwise) {
    if (_isWs(c) || c == _slash || c == _gt) {
      _pos++;
      state = _temp.toString() == 'script' ? stateIfScript : otherwise;
      _emitCodeUnit(c);
    } else if (_isAlpha(c)) {
      _pos++;
      _temp.writeCharCode(_isUpper(c) ? c + 0x20 : c);
      _emitCodeUnit(c);
    } else {
      // Reconsume in the state we came from.
      state = otherwise;
    }
  }

  void _scriptDataDoubleEscaped(int c) {
    switch (c) {
      case _dash:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscapedDash;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscapedLessThanSign;
        _emitCodeUnit(_lt);
      case _nul:
        _pos++;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        var j = _pos + 1;
        while (j < _len) {
          final d = _s.codeUnitAt(j);
          if (d == _dash || d == _lt || d == _nul) break;
          j++;
        }
        _emitRange(_pos, j);
        _pos = j;
    }
  }

  void _scriptDataDoubleEscapedDash(int c) {
    switch (c) {
      case _dash:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscapedDashDash;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscapedLessThanSign;
        _emitCodeUnit(_lt);
      case _nul:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscaped;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscaped;
        _emitCodeUnit(c);
    }
  }

  void _scriptDataDoubleEscapedDashDash(int c) {
    switch (c) {
      case _dash:
        _pos++;
        _emitCodeUnit(_dash);
      case _lt:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscapedLessThanSign;
        _emitCodeUnit(_lt);
      case _gt:
        _pos++;
        state = HtmlTokenizerState.scriptData;
        _emitCodeUnit(_gt);
      case _nul:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscaped;
        _appendText(_replacement, HtmlTextKind.other);
      case _eof:
        _emitEof();
      default:
        _pos++;
        state = HtmlTokenizerState.scriptDataDoubleEscaped;
        _emitCodeUnit(c);
    }
  }

  // --------------------------------------------------------------------------
  // Attributes

  void _beforeAttributeName(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _slash || c == _gt || c == _eof) {
      state = HtmlTokenizerState.afterAttributeName;
    } else if (c == _eq) {
      _pos++;
      _newAttr();
      _attrName.writeCharCode(_eq);
      state = HtmlTokenizerState.attributeName;
    } else {
      _newAttr();
      state = HtmlTokenizerState.attributeName;
    }
  }

  void _attributeNameState(int c) {
    if (_isWs(c) || c == _slash || c == _gt || c == _eof) {
      state = HtmlTokenizerState.afterAttributeName;
    } else if (c == _eq) {
      _pos++;
      state = HtmlTokenizerState.beforeAttributeValue;
    } else if (c == _nul) {
      _pos++;
      _attrName.write(_replacement);
    } else {
      // `"`, `'` and `<` are parse errors but still part of the name.
      _pos++;
      _attrName.writeCharCode(_isUpper(c) ? c + 0x20 : c);
    }
  }

  void _afterAttributeName(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _slash) {
      _pos++;
      state = HtmlTokenizerState.selfClosingStartTag;
    } else if (c == _eq) {
      _pos++;
      state = HtmlTokenizerState.beforeAttributeValue;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else if (c == _eof) {
      _emitEof();
    } else {
      _newAttr();
      state = HtmlTokenizerState.attributeName;
    }
  }

  void _beforeAttributeValue(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _quot) {
      _pos++;
      state = HtmlTokenizerState.attributeValueDoubleQuoted;
    } else if (c == _apos) {
      _pos++;
      state = HtmlTokenizerState.attributeValueSingleQuoted;
    } else if (c == _gt) {
      // Missing attribute value.
      _pos++;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else {
      state = HtmlTokenizerState.attributeValueUnquoted;
    }
  }

  void _attributeValueQuoted(int c, int quote) {
    if (c == quote) {
      _pos++;
      state = HtmlTokenizerState.afterAttributeValueQuoted;
    } else if (c == _amp) {
      _pos++;
      _returnState = state;
      _characterReference();
    } else if (c == _nul) {
      _pos++;
      _attrValue.write(_replacement);
    } else if (c == _eof) {
      _emitEof();
    } else {
      var j = _pos + 1;
      while (j < _len) {
        final d = _s.codeUnitAt(j);
        if (d == quote || d == _amp || d == _nul) break;
        j++;
      }
      _attrValue.write(_s.substring(_pos, j));
      _pos = j;
    }
  }

  void _attributeValueUnquoted(int c) {
    if (_isWs(c)) {
      _pos++;
      state = HtmlTokenizerState.beforeAttributeName;
    } else if (c == _amp) {
      _pos++;
      _returnState = HtmlTokenizerState.attributeValueUnquoted;
      _characterReference();
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else if (c == _nul) {
      _pos++;
      _attrValue.write(_replacement);
    } else if (c == _eof) {
      _emitEof();
    } else {
      // `"`, `'`, `<`, `=` and `` ` `` are parse errors but kept.
      _pos++;
      _attrValue.writeCharCode(c);
    }
  }

  void _afterAttributeValueQuoted(int c) {
    if (_isWs(c)) {
      _pos++;
      state = HtmlTokenizerState.beforeAttributeName;
    } else if (c == _slash) {
      _pos++;
      state = HtmlTokenizerState.selfClosingStartTag;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else if (c == _eof) {
      _emitEof();
    } else {
      state = HtmlTokenizerState.beforeAttributeName;
    }
  }

  void _selfClosingStartTag(int c) {
    if (c == _gt) {
      _pos++;
      _tag!.selfClosing = true;
      state = HtmlTokenizerState.data;
      _emitTag();
    } else if (c == _eof) {
      _emitEof();
    } else {
      state = HtmlTokenizerState.beforeAttributeName;
    }
  }

  // --------------------------------------------------------------------------
  // Comments

  void _bogusComment(int c) {
    if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitComment();
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else if (c == _nul) {
      _pos++;
      _comment.write(_replacement);
    } else {
      var j = _pos + 1;
      while (j < _len) {
        final d = _s.codeUnitAt(j);
        if (d == _gt || d == _nul) break;
        j++;
      }
      _comment.write(_s.substring(_pos, j));
      _pos = j;
    }
  }

  /// The states from "processing instruction open" to "processing instruction
  /// questionable", with the input after `<?`.
  void _processingInstruction() {
    final start = _pos;
    var i = start;
    bool isTarget(int c) => _isAlpha(c) || c == 0x5F || i > start && (c == _dash || _isDigit(c));
    while (i < _len && isTarget(_s.codeUnitAt(i))) {
      i++;
    }
    // One that does not end has no token.
    if (i == _len) {
      _pos = _len;
      _emitEof();
      return;
    }
    final target = _s.substring(start, i);
    final next = _s.codeUnitAt(i);
    final ends = _isSpace(next) || next == _question || next == _gt;
    if (target.isEmpty || !ends || _disallowedTargets.contains(asciiLowerCase(target))) {
      _comment
        ..clear()
        ..write('?')
        ..write(target);
      _pos = i;
      state = HtmlTokenizerState.bogusComment;
      return;
    }
    while (i < _len && _isSpace(_s.codeUnitAt(i))) {
      i++;
    }
    final end = _s.indexOf('>', i);
    if (end < 0) {
      _pos = _len;
      _emitEof();
      return;
    }
    _pos = end + 1;
    state = HtmlTokenizerState.data;
    _flushText();
    final hasMark = end > i && _s.codeUnitAt(end - 1) == _question;
    _sink.onProcessingInstruction(target, _s.substring(i, hasMark ? end - 1 : end));
  }

  static const Set<String> _disallowedTargets = {'xml', 'xml-stylesheet'};

  void _markupDeclarationOpen() {
    if (_startsWith('--', false)) {
      _pos += 2;
      _comment.clear();
      state = HtmlTokenizerState.commentStart;
    } else if (_startsWith('doctype', true)) {
      _pos += 7;
      state = HtmlTokenizerState.doctype;
    } else if (_startsWith('[CDATA[', false)) {
      _pos += 7;
      if (_sink.cdataAllowed) {
        state = HtmlTokenizerState.cdataSection;
      } else {
        _comment
          ..clear()
          ..write('[CDATA[');
        state = HtmlTokenizerState.bogusComment;
      }
    } else {
      _comment.clear();
      state = HtmlTokenizerState.bogusComment;
    }
  }

  void _commentStart(int c) {
    if (c == _dash) {
      _pos++;
      state = HtmlTokenizerState.commentStartDash;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitComment();
    } else {
      state = HtmlTokenizerState.comment;
    }
  }

  void _commentStartDash(int c) {
    if (c == _dash) {
      _pos++;
      state = HtmlTokenizerState.commentEnd;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitComment();
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else {
      _comment.writeCharCode(_dash);
      state = HtmlTokenizerState.comment;
    }
  }

  void _commentState(int c) {
    if (c == _lt) {
      _pos++;
      _comment.writeCharCode(_lt);
      state = HtmlTokenizerState.commentLessThanSign;
    } else if (c == _dash) {
      _pos++;
      state = HtmlTokenizerState.commentEndDash;
    } else if (c == _nul) {
      _pos++;
      _comment.write(_replacement);
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else {
      var j = _pos + 1;
      while (j < _len) {
        final d = _s.codeUnitAt(j);
        if (d == _lt || d == _dash || d == _nul) break;
        j++;
      }
      _comment.write(_s.substring(_pos, j));
      _pos = j;
    }
  }

  void _commentEndDash(int c) {
    if (c == _dash) {
      _pos++;
      state = HtmlTokenizerState.commentEnd;
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else {
      _comment.writeCharCode(_dash);
      state = HtmlTokenizerState.comment;
    }
  }

  void _commentEnd(int c) {
    if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitComment();
    } else if (c == _bang) {
      _pos++;
      state = HtmlTokenizerState.commentEndBang;
    } else if (c == _dash) {
      _pos++;
      _comment.writeCharCode(_dash);
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else {
      _comment.write('--');
      state = HtmlTokenizerState.comment;
    }
  }

  void _commentEndBang(int c) {
    if (c == _dash) {
      _pos++;
      _comment.write('--!');
      state = HtmlTokenizerState.commentEndDash;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitComment();
    } else if (c == _eof) {
      _emitComment();
      _emitEof();
    } else {
      _comment.write('--!');
      state = HtmlTokenizerState.comment;
    }
  }

  // --------------------------------------------------------------------------
  // DOCTYPE

  void _eofInDoctype() {
    _forceQuirks = true;
    _emitDoctype();
    _emitEof();
  }

  void _doctypeState(int c) {
    if (_isWs(c)) {
      _pos++;
      state = HtmlTokenizerState.beforeDoctypeName;
    } else if (c == _eof) {
      _newDoctype();
      _eofInDoctype();
    } else {
      // `>` and anything else: reconsume in the before DOCTYPE name state.
      state = HtmlTokenizerState.beforeDoctypeName;
    }
  }

  void _beforeDoctypeName(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _gt) {
      _pos++;
      _newDoctype();
      _forceQuirks = true;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _newDoctype();
      _eofInDoctype();
    } else {
      _pos++;
      _newDoctype();
      final name = _doctypeName = StringBuffer();
      if (c == _nul) {
        name.write(_replacement);
      } else {
        name.writeCharCode(_isUpper(c) ? c + 0x20 : c);
      }
      state = HtmlTokenizerState.doctypeName;
    }
  }

  void _doctypeNameState(int c) {
    if (_isWs(c)) {
      _pos++;
      state = HtmlTokenizerState.afterDoctypeName;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _eofInDoctype();
    } else {
      _pos++;
      if (c == _nul) {
        _doctypeName!.write(_replacement);
      } else {
        _doctypeName!.writeCharCode(_isUpper(c) ? c + 0x20 : c);
      }
    }
  }

  void _afterDoctypeName(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _eofInDoctype();
    } else if (_startsWith('public', true)) {
      _pos += 6;
      state = HtmlTokenizerState.afterDoctypePublicKeyword;
    } else if (_startsWith('system', true)) {
      _pos += 6;
      state = HtmlTokenizerState.afterDoctypeSystemKeyword;
    } else {
      _forceQuirks = true;
      state = HtmlTokenizerState.bogusDoctype;
    }
  }

  void _startIdentifier(bool public, int quote) {
    if (public) {
      _publicId = StringBuffer();
      state = quote == _quot
          ? HtmlTokenizerState.doctypePublicIdentifierDoubleQuoted
          : HtmlTokenizerState.doctypePublicIdentifierSingleQuoted;
    } else {
      _systemId = StringBuffer();
      state = quote == _quot
          ? HtmlTokenizerState.doctypeSystemIdentifierDoubleQuoted
          : HtmlTokenizerState.doctypeSystemIdentifierSingleQuoted;
    }
  }

  /// After DOCTYPE public / system keyword states.
  void _afterDoctypeKeyword(int c, bool public) {
    if (_isWs(c)) {
      _pos++;
      state = public
          ? HtmlTokenizerState.beforeDoctypePublicIdentifier
          : HtmlTokenizerState.beforeDoctypeSystemIdentifier;
    } else {
      _beforeDoctypeIdentifier(c, public);
    }
  }

  /// Before DOCTYPE public / system identifier states.
  void _beforeDoctypeIdentifier(int c, bool public) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _quot || c == _apos) {
      _pos++;
      _startIdentifier(public, c);
    } else if (c == _gt) {
      _pos++;
      _forceQuirks = true;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _eofInDoctype();
    } else {
      _forceQuirks = true;
      state = HtmlTokenizerState.bogusDoctype;
    }
  }

  void _doctypeIdentifierQuoted(int c, int quote, bool public) {
    final buf = public ? _publicId! : _systemId!;
    if (c == quote) {
      _pos++;
      state = public ? HtmlTokenizerState.afterDoctypePublicIdentifier : HtmlTokenizerState.afterDoctypeSystemIdentifier;
    } else if (c == _nul) {
      _pos++;
      buf.write(_replacement);
    } else if (c == _gt) {
      _pos++;
      _forceQuirks = true;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _eofInDoctype();
    } else {
      _pos++;
      buf.writeCharCode(c);
    }
  }

  /// After DOCTYPE public identifier ([between] false) and between DOCTYPE
  /// public and system identifiers ([between] true) states.
  void _afterDoctypePublicIdentifier(int c, bool between) {
    if (_isWs(c)) {
      _pos++;
      if (!between) state = HtmlTokenizerState.betweenDoctypePublicAndSystemIdentifiers;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _quot || c == _apos) {
      _pos++;
      _startIdentifier(false, c);
    } else if (c == _eof) {
      _eofInDoctype();
    } else {
      _forceQuirks = true;
      state = HtmlTokenizerState.bogusDoctype;
    }
  }

  void _afterDoctypeSystemIdentifier(int c) {
    if (_isWs(c)) {
      _pos++;
    } else if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _eofInDoctype();
    } else {
      // Unexpected character: does not set force-quirks.
      state = HtmlTokenizerState.bogusDoctype;
    }
  }

  void _bogusDoctype(int c) {
    if (c == _gt) {
      _pos++;
      state = HtmlTokenizerState.data;
      _emitDoctype();
    } else if (c == _eof) {
      _emitDoctype();
      _emitEof();
    } else {
      _pos++;
    }
  }

  // --------------------------------------------------------------------------
  // CDATA

  void _cdataSection(int c) {
    if (c == _rbracket) {
      _pos++;
      state = HtmlTokenizerState.cdataSectionBracket;
    } else if (c == _eof) {
      _emitEof();
    } else if (c == _nul) {
      _pos++;
      _emitCodeUnit(_nul);
    } else {
      var j = _pos + 1;
      while (j < _len) {
        final d = _s.codeUnitAt(j);
        if (d == _rbracket || d == _nul) break;
        j++;
      }
      _emitRange(_pos, j);
      _pos = j;
    }
  }
}
