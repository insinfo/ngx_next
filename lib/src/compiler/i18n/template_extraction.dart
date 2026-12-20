// Extraction of the `$localize` messages of a component template, as `ng extract-i18n` sees them.
//
// Angular's `ng extract-i18n` compiles the application, then `@angular/localize/tools` finds every
// `$localize` tagged template in the output, parses it with `ɵparseMessage` and maps its locations
// back to the templates through source maps. ngx compiles templates itself, so it produces the very
// same `ParsedMessage`s directly from the template:
//
//   1. the template is parsed and run through the i18n meta passes exactly like
//      `parseTemplate()` (render3/view/template.ts) does: `I18nMetaVisitor` before whitespace
//      removal, `WhitespaceVisitor` + a second `I18nMetaVisitor` pass when whitespace is not
//      preserved (message ids and legacy ids come from the first pass, message text from the
//      second, like Ivy);
//   2. the messages that the template pipeline turns into `$localize` calls are collected: i18n
//      blocks (`i18n` attribute), their ICU sub-messages, translatable attributes (`i18n-*`) and
//      ICUs outside of i18n blocks (which `wrapI18nIcus` wraps in their own block). An ICU that is
//      the only content of an i18n block shares the block's message (same context upstream);
//   3. each message is serialized with `LocalizedMessage` (the `$localize` cooked/raw strings of
//      `o.LocalizedString`) and parsed with `parseMessage()`, with the locations the source maps
//      would give: the message span, the message part spans and the placeholder spans.
//
// The result feeds the `@angular/localize/tools` serializers (lib/src/localize/tools).

import '../../localize/messages.dart';
import '../dart_scanner/literal_offsets.dart';
import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_parser.dart';
import '../ml_parser/html_whitespaces.dart' show WhitespaceVisitor;
import '../ml_parser/lexer.dart' show TokenizeOptions;
import '../parse_util.dart';
import 'i18n_ast.dart' as i18n;
import 'localize_utils.dart';
import 'meta.dart';

/// `LEADING_TRIVIA_CHARS` of render3/view/template.ts.
const List<String> LEADING_TRIVIA_CHARS = <String>[' ', '\n', '\r', '\t'];

/// Options of [extractTemplateMessages] (the i18n relevant subset of `ParseTemplateOptions`).
class TemplateExtractionOptions {
  const TemplateExtractionOptions({
    this.preserveWhitespaces = false,
    this.enableI18nLegacyMessageIdFormat = true,
    this.preserveSignificantWhitespace = true,
    this.i18nNormalizeLineEndingsInICUs = false,
    this.enableBlockSyntax = true,
    this.enableLetSyntax = true,
    this.inline,
  });

  /// The component's `preserveWhitespaces` (Angular default: `false`).
  final bool preserveWhitespaces;

  /// Whether legacy (XLIFF 1.2 sha1 / XMB decimal) ids are attached to the messages
  /// (`enableI18nLegacyMessageIdFormat`, Angular default: `true`).
  final bool enableI18nLegacyMessageIdFormat;

  /// `preserveSignificantWhitespace` (Angular default: `true`).
  final bool preserveSignificantWhitespace;

  /// `i18nNormalizeLineEndingsInICUs` (Angular default: `false`).
  final bool i18nNormalizeLineEndingsInICUs;

  final bool enableBlockSyntax;
  final bool enableLetSyntax;

  /// The Dart source of an inline template, which the locations of its messages and errors refer
  /// to. Null for a template that is a file.
  final InlineTemplateSource? inline;
}

/// Where the places of an inline template are in the Dart library that declares it.
///
/// Angular parses the template out of the TypeScript source (`escapedString` and a lexer `range`),
/// so its spans are places of that file. Here the template is the value of its literal, and
/// [TemplateSourceMap] gives the place of each character: escape sequences, adjacent literals and
/// the dropped first line of a multi-line string do not move what follows them.
class InlineTemplateSource {
  /// The [template] of the literal (or adjacent literals) from [start] to [end] of [source], the
  /// library at [path].
  InlineTemplateSource(String source, String path, this.start, int end, String template)
      : _file = ParseSourceFile(source, path),
        _map = _mapOf(source, start, end, template);

  static TemplateSourceMap? _mapOf(String source, int start, int end, String template) {
    final decoded = decodeDartStringLiteral(source, start, end);
    return decoded.value == template ? decoded.map : null;
  }

  final ParseSourceFile _file;

  /// Where the literal starts.
  final int start;

  /// Null when the source does not decode to the template: its places are then [start].
  final TemplateSourceMap? _map;

  late final List<int> _lines = [
    0,
    for (var i = _file.content.indexOf('\n'); i >= 0; i = _file.content.indexOf('\n', i + 1)) i + 1,
  ];

  ParseLocation _location(int offset) {
    var low = 0;
    var high = _lines.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_lines[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return ParseLocation(_file, offset, low, offset - _lines[low]);
  }

  /// [span], of the template, in the library.
  ParseSourceSpan spanOf(ParseSourceSpan span) {
    final map = _map;
    if (map == null) {
      final place = _location(start);
      return ParseSourceSpan(place, place, place, span.details);
    }
    final from = map.toFile(span.start.offset);
    final to = map.toFileEnd(span.end.offset);
    return ParseSourceSpan(
      _location(from),
      _location(to < from ? from : to),
      _location(map.toFile(span.fullStart.offset)),
      span.details,
    );
  }

  /// The source of [span], of the template: what the library has there, or the text of the template
  /// when it is not in the library.
  String textOf(ParseSourceSpan span) => (_map == null ? span : spanOf(span)).toString();
}

/// The result of [extractTemplateMessages].
class TemplateExtractionResult {
  TemplateExtractionResult(this.messages, this.errors);

  /// The `$localize` messages of the template, in template order (ICU sub-messages first).
  final List<ParsedMessage> messages;

  /// HTML parse errors and i18n meta errors. When not empty, [messages] is empty (like
  /// `parseTemplate()`, which bails out).
  final List<ParseError> errors;
}

/// Extracts the `$localize` messages of [template].
///
/// [url] is the template URL used for spans; [filePath] the (absolute) path reported in the
/// message locations (defaults to [url]): for inline templates it is the Dart file.
TemplateExtractionResult extractTemplateMessages(
  String template,
  String url, {
  String? filePath,
  TemplateExtractionOptions options = const TemplateExtractionOptions(),
}) {
  final parseResult = HtmlParser().parse(
    template,
    url,
    TokenizeOptions(
      leadingTriviaChars: LEADING_TRIVIA_CHARS,
      i18nNormalizeLineEndingsInICUs: options.i18nNormalizeLineEndingsInICUs,
      tokenizeExpansionForms: true,
      tokenizeBlocks: options.enableBlockSyntax,
      tokenizeLet: options.enableLetSyntax,
    ),
  );
  if (parseResult.errors.isNotEmpty) {
    return TemplateExtractionResult(<ParsedMessage>[], _errorsIn(options.inline, parseResult.errors));
  }

  final rootNodes = runI18nMetaPasses(parseResult.rootNodes, options);
  if (rootNodes.errors.isNotEmpty) {
    return TemplateExtractionResult(<ParsedMessage>[], _errorsIn(options.inline, rootNodes.errors));
  }

  final messages = collectLocalizeMessages(rootNodes.nodes);
  final file = filePath ?? url;
  return TemplateExtractionResult(
    [for (final message in messages) toParsedMessage(message, file, options.inline)],
    <ParseError>[],
  );
}

List<ParseError> _errorsIn(InlineTemplateSource? inline, List<ParseError> errors) => inline == null
    ? errors
    : [for (final e in errors) ParseError(inline.spanOf(e.span), e.msg, e.level, e.relatedError)];

/// The result of [runI18nMetaPasses].
class I18nMetaResult {
  I18nMetaResult(this.nodes, this.errors, this.hasI18nMeta);

  final List<html.Node> nodes;
  final List<ParseError> errors;
  final bool hasI18nMeta;
}

/// Runs the i18n meta passes of `parseTemplate()` over [rootNodes].
I18nMetaResult runI18nMetaPasses(List<html.Node> rootNodes, TemplateExtractionOptions options) {
  // We need to use the same `retainEmptyTokens` value for both parses to avoid
  // causing a mismatch when reusing source spans, even if the
  // `preserveSignificantWhitespace` behavior is different between the two
  // parses.
  final retainEmptyTokens = !options.preserveSignificantWhitespace;

  // process i18n meta information (scan attributes, generate ids)
  // before we run whitespace removal process, because existing i18n
  // extraction process (ng extract-i18n) relies on a raw content to generate
  // message ids
  final i18nMetaVisitor = I18nMetaVisitor(
    keepI18nAttrs: !options.preserveWhitespaces,
    enableI18nLegacyMessageIdFormat: options.enableI18nLegacyMessageIdFormat,
    preserveSignificantWhitespace: options.preserveSignificantWhitespace,
    retainEmptyTokens: retainEmptyTokens,
  );
  final i18nMetaResult = i18nMetaVisitor.visitAllWithErrors(rootNodes);
  if (i18nMetaResult.errors.isNotEmpty) {
    return I18nMetaResult(i18nMetaResult.rootNodes, i18nMetaResult.errors, true);
  }
  var nodes = i18nMetaResult.rootNodes;

  if (!options.preserveWhitespaces) {
    // Always preserve significant whitespace here because this is used to generate the
    // `$localize` calls which should retain significant whitespace in order to render the correct
    // output (see `parseTemplate()`, including its note on `html.visitAll` vs
    // `visitAllWithSiblings`).
    nodes = html
        .visitAll(
          WhitespaceVisitor(
            /* preserveSignificantWhitespace */ true,
            /* originalNodeMap */ null,
            /* requireContext */ false,
          ),
          nodes,
        )
        .cast<html.Node>()
        .toList();

    // run i18n meta visitor again in case whitespaces are removed (because that might affect
    // generated i18n message content) and first pass indicated that i18n content is present in a
    // template. During this pass i18n IDs generated at the first pass will be preserved, so we can
    // mimic existing extraction process (ng extract-i18n)
    if (i18nMetaVisitor.hasI18nMeta) {
      nodes = html
          .visitAll(
            I18nMetaVisitor(
              keepI18nAttrs: false,
              enableI18nLegacyMessageIdFormat: false,
              preserveSignificantWhitespace: true,
              retainEmptyTokens: retainEmptyTokens,
            ),
            nodes,
          )
          .cast<html.Node>()
          .toList();
    }
  }
  return I18nMetaResult(nodes, const <ParseError>[], i18nMetaVisitor.hasI18nMeta);
}

/// Collects, in template order, the messages that become `$localize` calls (see the file header).
List<i18n.Message> collectLocalizeMessages(List<html.Node> rootNodes) {
  final collector = _LocalizeMessageCollector();
  html.visitAll(collector, rootNodes, false);
  return collector.messages;
}

class _LocalizeMessageCollector extends html.RecursiveVisitor {
  final List<i18n.Message> messages = <i18n.Message>[];
  final Set<i18n.Message> _seen = Set<i18n.Message>.identity();

  void _addWithSubMessages(i18n.Message message) {
    // Sub-messages are collected (and emitted) before the message referencing them.
    for (final node in message.nodes) {
      _collectSubMessages(node, message);
    }
    if (_seen.add(message)) messages.add(message);
  }

  void _collectSubMessages(i18n.Node node, i18n.Message parent) {
    if (node is i18n.IcuPlaceholder) {
      final sub = parent.placeholderToMessage[node.name];
      if (sub != null) _addWithSubMessages(sub);
    } else if (node is i18n.Container) {
      for (final child in node.children) {
        _collectSubMessages(child, parent);
      }
    } else if (node is i18n.TagPlaceholder) {
      for (final child in node.children) {
        _collectSubMessages(child, parent);
      }
    } else if (node is i18n.BlockPlaceholder) {
      for (final child in node.children) {
        _collectSubMessages(child, parent);
      }
    }
  }

  @override
  Object? visitElement(html.Element element, Object? context) {
    final inI18nBlock = context == true;
    final meta = element.i18n;
    final isRoot = !inI18nBlock && meta is i18n.Message;
    if (isRoot) _addWithSubMessages(meta);
    for (final attr in element.attrs) {
      final attrMeta = attr.i18n;
      if (attrMeta is i18n.Message) _addWithSubMessages(attrMeta);
    }
    html.visitAll(this, element.children, inI18nBlock || isRoot);
    return null;
  }

  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    // Inside an i18n block an ICU is either a sub-message (collected through its parent's
    // placeholders) or the block's only content (sharing the block's message).
    if (context != true) {
      final meta = expansion.i18n;
      if (meta is i18n.Message) _addWithSubMessages(meta);
    }
    // ICU cases are not visited by the i18n meta pass: nothing to collect inside.
    return null;
  }

  @override
  Object? visitBlock(html.Block block, Object? context) {
    html.visitAll(this, block.children, context);
    return null;
  }
}

/// Converts [message] into the `ParsedMessage` that `@angular/localize/tools` would extract from
/// its compiled `$localize` call, with locations in [file]: those of [inline] when the template is
/// an inline one.
ParsedMessage toParsedMessage(i18n.Message message, String file, [InlineTemplateSource? inline]) {
  final localized = LocalizedMessage.fromMessage(message);
  final parts = localized.toTemplateStringsArray();
  final messagePartLocations = <SourceLocation?>[
    for (var i = 0; i < localized.messageParts.length; i++)
      _toSourceLocation(localized.getMessagePartSourceSpan(i), file, inline),
  ];
  final expressionLocations = <SourceLocation?>[
    for (var i = 0; i < localized.placeHolderNames.length; i++)
      _toSourceLocation(localized.getPlaceholderSourceSpan(i), file, inline),
  ];
  return parseMessage(
    parts,
    // The substitution values are irrelevant for extraction; upstream they are the compiled
    // placeholder params.
    List<Object?>.filled(localized.placeHolderNames.length, null),
    _toSourceLocation(localized.sourceSpan, file, inline),
    messagePartLocations,
    expressionLocations,
  );
}

SourceLocation? _toSourceLocation(ParseSourceSpan? span, String file, InlineTemplateSource? inline) {
  if (span == null) return null;
  final valid = span.start.offset <= span.end.offset && span.end.offset <= span.start.file.content.length;
  final ParseSourceSpan(:start, :end) = inline?.spanOf(span) ?? span;
  return SourceLocation(
    start: SourcePosition(start.line, start.col),
    end: SourcePosition(end.line, end.col),
    file: file,
    // Upstream (source-mapped location): the trimmed original source text, possibly ''.
    text: valid ? (inline?.textOf(span) ?? span.toString()).trim() : null,
  );
}
