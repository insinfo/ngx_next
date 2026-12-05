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
import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_parser.dart';
import '../ml_parser/html_whitespaces.dart' show WhitespaceVisitor;
import '../ml_parser/lexer.dart' show LexerRange, TokenizeOptions;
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
    this.range,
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

  /// Position of the template inside its file (inline templates), so that line/column numbers
  /// refer to the file that declares the template.
  final LexerRange? range;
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
      range: options.range,
      i18nNormalizeLineEndingsInICUs: options.i18nNormalizeLineEndingsInICUs,
      tokenizeExpansionForms: true,
      tokenizeBlocks: options.enableBlockSyntax,
      tokenizeLet: options.enableLetSyntax,
    ),
  );
  if (parseResult.errors.isNotEmpty) {
    return TemplateExtractionResult(<ParsedMessage>[], parseResult.errors);
  }

  final rootNodes = runI18nMetaPasses(parseResult.rootNodes, options);
  if (rootNodes.errors.isNotEmpty) {
    return TemplateExtractionResult(<ParsedMessage>[], rootNodes.errors);
  }

  final messages = collectLocalizeMessages(rootNodes.nodes);
  final file = filePath ?? url;
  return TemplateExtractionResult(
    [for (final message in messages) toParsedMessage(message, file)],
    <ParseError>[],
  );
}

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
/// its compiled `$localize` call, with locations in [file].
ParsedMessage toParsedMessage(i18n.Message message, String file) {
  final localized = LocalizedMessage.fromMessage(message);
  final parts = localized.toTemplateStringsArray();
  final messagePartLocations = <SourceLocation?>[
    for (var i = 0; i < localized.messageParts.length; i++)
      _toSourceLocation(localized.getMessagePartSourceSpan(i), file),
  ];
  final expressionLocations = <SourceLocation?>[
    for (var i = 0; i < localized.placeHolderNames.length; i++)
      _toSourceLocation(localized.getPlaceholderSourceSpan(i), file),
  ];
  return parseMessage(
    parts,
    // The substitution values are irrelevant for extraction; upstream they are the compiled
    // placeholder params.
    List<Object?>.filled(localized.placeHolderNames.length, null),
    _toSourceLocation(localized.sourceSpan, file),
    messagePartLocations,
    expressionLocations,
  );
}

SourceLocation? _toSourceLocation(ParseSourceSpan? span, String file) {
  if (span == null) return null;
  final start = span.start;
  final end = span.end;
  final content = start.file.content;
  final text = start.offset <= end.offset && end.offset <= content.length
      ? content.substring(start.offset, end.offset).trim()
      : null;
  return SourceLocation(
    start: SourcePosition(start.line, start.col),
    end: SourcePosition(end.line, end.col),
    file: file,
    // Upstream (source-mapped location): the trimmed original source text, possibly ''.
    text: text,
  );
}
