// View generator: compiles a component template (render3 AST) into typed
// Dart view classes.
//
// Plays the role of Angular's template pipeline (template/pipeline: ingest →
// phases → reify) for a Dart target, with one difference in shape: instead of
// instruction arrays interpreted against an LView, every template becomes a
// class whose fields hold nodes, directive instances and previous binding
// values, with a `createView()` and an `updateView()` method. Template
// variables (`@for` items, `@if` aliases, `@let`) become `late var` fields whose
// types Dart infers from the template expressions, so templates are
// type-checked by the Dart compiler itself.
//
// Semantics follow Ivy:
// * bindings are compared with `Object.is` semantics (`bindingUpdated`),
// * pre-order hooks (OnChanges/OnInit/DoCheck) run right after the inputs of
//   their element are set, in template order,
// * content projection slots are assigned at compile time with the CSS
//   selector matching of `ɵɵprojectionDef` (the CLI sees the child template),
// * pure pipes and non-constant literals are memoized (`ɵɵpipeBindN`,
//   `ɵɵpureFunctionN`),
// * static attributes initialize matching directive inputs at creation.
import '../../core/i18n/i18n_postprocess.dart' show i18nPostprocess;
import '../../core/render/key_events.dart' show keyCodeEventName;
import '../core.dart' show CUSTOM_ELEMENTS_SCHEMA, NO_ERRORS_SCHEMA, SchemaMetadata, SecurityContext;
import '../dart_scanner/dart_scanner.dart'
    show
        BoolLiteral,
        DartClassInfo,
        ConstExpr,
        DartDirectiveKind,
        DartMethodKind,
        Identifier,
        Instantiation,
        ListLiteral,
        PropertyAccess,
        SpreadElement,
        StringLiteral;
import '../dart_scanner/literal_offsets.dart' show TemplateSourceMap, decodeDartStringLiteral;
import '../directive_matching.dart';
import '../expression_parser/expression_parser.dart' as e;
import '../i18n/compile_time_translation.dart' show CompileTimeTranslator;
import '../i18n/i18n_ast.dart' as i18n;
import '../i18n/i18n_util.dart' show formatI18nPlaceholderName, icuFromI18nMessage;
import '../i18n/localize_utils.dart' show LocalizedMessage;
import '../ml_parser/tags.dart' show splitNsName;
import '../ngx/compat_dialect.dart' show isDomElementType, iterableElementType;
import '../ngx/certain_types.dart';
import '../ngx/extended_diagnostics.dart' hide runExtendedChecks;
import '../ngx/extended_diagnostics.dart' as extended;
import '../ngx/compiler.dart';
import '../ngx/host_directives.dart' show dedupeHostDirectives;
import '../ngx/member_types.dart';
import '../ngx/metadata.dart';
import '../ngx/program.dart';
import '../ngx/source_spans.dart';
import '../parse_util.dart';
import '../render3/r3_ast.dart' as t;
import '../template_parser/binding_parser.dart' show BindingParser, calcPossibleSecurityContexts;
import '../render3/template.dart' show ParseTemplateOptions, ParsedTemplate, makeBindingParser, parseTemplate;
import '../render3/util.dart' show createCssSelectorFromNode, isI18nAttribute;
import '../schema/dom_element_schema_registry.dart';
import '../shadow_css.dart' show CONTENT_ATTR, HOST_ATTR, compileStyles, namespaceCssVariables;
import '../styles/style_options.dart';
import '../styles/stylesheet_compiler.dart';
import 'code_writer.dart';
import 'defer_usage.dart' as defer_usage;
import 'expression_translator.dart';

part 'boundary_codegen.dart';
part 'i18n_codegen.dart';

/// Styles of a component compiled for its effective encapsulation.
class _ComponentStyles {
  _ComponentStyles(this.styles, this.externalStyles, this.encapsulation);
  final List<String> styles;
  final List<String> externalStyles;
  final Encapsulation encapsulation;
}

/// Parsed template of a component, cached per component.
class _TemplateInfo {
  _TemplateInfo(this.text, this.parsed, this.contentSelectors, this.contentSlots, this.baseOffset, this.filePath);

  final String text;
  final ParsedTemplate parsed;

  /// `<ng-content>` selectors in slot order.
  final List<String> contentSelectors;

  /// Slot index of each `<ng-content>` node.
  final Map<t.Content, int> contentSlots;

  /// Offset of the template text in the Dart source (inline templates).
  final int baseOffset;

  /// Path of the template file (templateUrl), or null.
  final String? filePath;

  /// Maps template offsets of an inline template to offsets of its Dart
  /// source (escapes included), for the source as it was last read; null
  /// when the literal could not be decoded to the template.
  (String, TemplateSourceMap?)? _literal;

  /// The literal map of [m]'s inline template (see [_literal]).
  TemplateSourceMap? _literalMap(ComponentMeta m) {
    final source = m.sourceUnit.source;
    var literal = _literal;
    if (literal == null || !identical(literal.$1, source)) {
      final off = m.templateOffset;
      final litEnd = m.templateEnd;
      TemplateSourceMap? map;
      if (off != null && litEnd != null) {
        final decoded = decodeDartStringLiteral(source, off, litEnd);
        if (decoded.value == text) map = decoded.map;
      }
      literal = _literal = (source, map);
    }
    return literal.$2;
  }

  /// The offsets in [m]'s Dart source of the range [start, end) of its
  /// inline template: exact through escapes and adjacent literals when the
  /// literal decodes to the template, else relative to the start of the
  /// literal's content.
  (int, int) sourceRange(ComponentMeta m, int start, int end) {
    final map = _literalMap(m);
    if (map == null) return (baseOffset + start, baseOffset + end);
    return (map.toFile(start), map.toFileEnd(end));
  }

  /// The file location of the template range [start, end) of [m]'s
  /// template (see `ngx/source_spans.dart`).
  SourceSpanTarget spanTarget(ComponentMeta m, int start, int end) {
    final path = filePath;
    if (path != null) return SourceSpanTarget(path, start, end, text);
    final (s, e) = sourceRange(m, start, end);
    return SourceSpanTarget(m.sourceUnit.path, s, e, m.sourceUnit.source);
  }
}

/// The `$event` of a DOM event listener in an AngularDart template: the
/// native event (see `_handlerBody`).
const String compatDomEvent = r'ngx.typedValue($event.native)';

/// [compatDomEvent] when a member of it is read, without package:web.
const String _dynamicDomEvent = r'($event.native as dynamic)';

class ViewGenerator implements TemplateCompiler {
  ViewGenerator(this.program,
      {this.externalRuntimeStyles = false,
      this.translators = const [],
      this.extendedDiagnostics = const ExtendedDiagnosticsOptions(),
      StylesheetCompiler? stylesheets,
      bool recordSourceSpans = true})
      : sourceSpans = recordSourceSpans ? SourceSpanRecorder() : null,
        stylesheets = stylesheets ??
            StylesheetCompiler(
                readFile: program.readFile,
                packageResolver: program.packages.resolve,
                packageUrlFor: program.packages.canonicalize);

  final Program program;
  late final MemberTypes memberTypes = MemberTypes(program);

  /// Records the template span of the generated code (see
  /// `ngx/source_spans.dart`), or null when spans are not recorded.
  @override
  final SourceSpanRecorder? sourceSpans;

  /// Compiles Sass and Less stylesheets (the style URLs of such files, and inline
  /// styles per its `inlineStyleLanguage` option). Builds share one across
  /// incremental builds (it caches compiled stylesheets).
  final StylesheetCompiler stylesheets;

  /// Port of ngtsc's `externalRuntimeStyles` option: `styleUrls` are not
  /// inlined but emitted as URLs the component links at runtime
  /// (`<link rel="stylesheet">`, Angular's `ɵɵExternalStylesFeature`), for
  /// development servers that hot-swap stylesheets.
  ///
  /// TODO(dev-server): `ngx serve` does not encapsulate the stylesheets it
  /// serves yet (Angular's dev server shims requests carrying the `ngcomp`
  /// and `e` search parameters with `encapsulateStyle`), so emulated
  /// components linking external styles are not scoped.
  final bool externalRuntimeStyles;

  /// The categories of the extended diagnostics (see `extended_diagnostics.dart`).
  final ExtendedDiagnosticsOptions extendedDiagnostics;

  @override
  bool get eagerByDefault => extendedDiagnostics.eagerByDefault;

  /// Translations inlined at build time, one translator per locale (see `i18n_codegen.dart`).
  final List<CompileTimeTranslator> translators;
  final DomElementSchemaRegistry _registry = DomElementSchemaRegistry();
  final Map<String, _TemplateInfo> _templates = {};

  // ---------------------------------------------------------------------------
  // Templates and resources
  // ---------------------------------------------------------------------------

  String? _readResource(ComponentMeta m, String url, List<NgxDiagnostic> diagnostics, {required bool template}) {
    final path = program.resourcePath(m.sourceUnit, url);
    final text = path == null ? null : program.readResource(path);
    if (text == null) {
      diagnostics.add(NgxDiagnostic(m.sourceUnit, m.classInfo.offset, m.classInfo.nameOffset + m.name.length,
          "Could not read ${template ? 'template' : 'style'} '$url' of ${m.name}",
          code: 'NG2008'));
    }
    return text;
  }

  /// Offset of the first character of an inline template's value.
  int _inlineBase(ComponentMeta m) {
    final off = m.templateOffset;
    if (off == null) return 0;
    return _literalContentBase(m, off);
  }

  /// Offset of the first character of the value of the string literal at
  /// [off] in [m]'s source.
  static int _literalContentBase(ComponentMeta m, int off) {
    final src = m.sourceUnit.source;
    var i = off;
    if (i < src.length && (src.codeUnitAt(i) == 0x72 || src.codeUnitAt(i) == 0x52)) i++; // r
    if (src.startsWith("'''", i) || src.startsWith('"""', i)) {
      i += 3;
      // A newline right after an opening triple quote is not part of the value.
      if (src.startsWith('\r\n', i)) {
        i += 2;
      } else if (src.startsWith('\n', i)) {
        i += 1;
      }
    } else if (i < src.length) {
      i += 1;
    }
    return i;
  }

  _TemplateInfo? _template(ComponentMeta m, List<NgxDiagnostic> diagnostics) {
    final key = '${m.library.uri}#${m.name}';
    String? text = m.template;
    String? filePath;
    var base = 0;
    if (text != null) {
      base = _inlineBase(m);
    } else if (m.templateUrl != null) {
      text = _readResource(m, m.templateUrl!, diagnostics, template: true);
      filePath = program.resourcePath(m.sourceUnit, m.templateUrl!);
    } else {
      diagnostics.add(NgxDiagnostic(m.sourceUnit, m.classInfo.offset, m.classInfo.nameOffset + m.name.length,
          'Component ${m.name} is missing a template',
          code: 'NG2001'));
    }
    if (text == null) return null;
    // Parsed templates are reused across incremental builds (and by parents
    // reading a child's ng-content selectors) while their text is unchanged.
    final cached = _templates[key];
    if (cached != null && cached.baseOffset == base && cached.filePath == filePath && cached.text == text)
      return cached;
    final parsed = parseTemplate(
      text,
      filePath ?? '${m.library.uri}#${m.name}',
      // Legacy ids are part of the `$localize` metadata, like `ngx extract-i18n` (and Angular's
      // default `enableI18nLegacyMessageIdFormat`), so XLIFF 1.2 / XMB translations resolve.
      ParseTemplateOptions(
          preserveWhitespaces: m.preserveWhitespaces,
          enableI18nLegacyMessageIdFormat: true,
          // The line endings of inline templates are always normalized.
          i18nNormalizeLineEndingsInICUs: filePath == null || extendedDiagnostics.i18nNormalizeLineEndingsInICUs,
          angularDart: m.isCompat),
    );
    final selectors = <String>[];
    final slots = <t.Content, int>{};
    _walk(parsed.nodes, (n) {
      if (n is t.Content) {
        slots[n] = selectors.length;
        selectors.add(n.selector);
      }
    });
    return _templates[key] = _TemplateInfo(text, parsed, selectors, slots, base, filePath);
  }

  /// Pre-order traversal of all template nodes, including block bodies.
  static void _walk(List<t.Node> nodes, void Function(t.Node) visit) {
    for (final n in nodes) {
      visit(n);
      for (final children in _childLists(n)) {
        _walk(children, visit);
      }
    }
  }

  static List<List<t.Node>> _childLists(t.Node n) {
    if (n is t.Element) return [n.children];
    if (n is t.Template) return [n.children];
    if (n is t.Content) return [n.children];
    if (n is t.IfBlock) return [for (final b in n.branches) b.children];
    if (n is t.SwitchBlock) return [for (final g in n.groups) g.children];
    if (n is t.ForLoopBlock) return [n.children, if (n.empty != null) n.empty!.children];
    if (n is t.BoundaryBlock) return [n.children, for (final e in n.errorBlocks) e.children];
    if (n is t.DeferredBlock) {
      return [
        n.children,
        if (n.placeholder != null) n.placeholder!.children,
        if (n.loading != null) n.loading!.children,
        if (n.error != null) n.error!.children,
      ];
    }
    return const [];
  }

  // ---------------------------------------------------------------------------
  // TemplateCompiler
  // ---------------------------------------------------------------------------

  @override
  CompiledTemplate compileComponent(
      ComponentMeta meta, String componentId, CompilationScope scope, CodeWriter out, List<NgxDiagnostic> diagnostics) {
    final info = _template(meta, diagnostics);
    final styles = _styles(meta, info, diagnostics);
    final c = _Component(this, meta, componentId, scope, info, diagnostics);
    if (info != null) {
      for (final err in info.parsed.errors ?? const <ParseError>[]) {
        c.diagnostic(err.span.start.offset, err.span.end.offset, err.msg, isError: err.level == ParseErrorLevel.ERROR);
      }
      c.compile(info.parsed.nodes);
      c.runExtendedChecks(info.parsed.nodes);
    } else {
      c.compile(const []);
    }
    c.emit(out);
    return CompiledTemplate(c.rootView.className, info?.contentSelectors ?? const [], styles.styles,
        externalStyles: styles.externalStyles, encapsulation: styles.encapsulation, usesWebTypes: c.usesWebTypes);
  }

  /// Collects and compiles the styles of [m], as ngtsc's component handler
  /// (`resolve`) and `compileComponentFromMetadata` do:
  ///
  /// * order: `styleUrls` (decorator, then `<link rel="stylesheet">` of the
  ///   template) precede inline `styles`, then the template's `<style>`s;
  /// * CSS variables get the `%NS%` namespace placeholder
  ///   (`namespaceCssVariables`);
  /// * emulated styles are scoped with ShadowCss for the `%COMP%`
  ///   placeholder attributes, replaced at runtime with
  ///   `<appId>-<componentId>`;
  /// * an emulated component without styles is compiled with no
  ///   encapsulation (no attributes are added to its elements).
  _ComponentStyles _styles(ComponentMeta m, _TemplateInfo? info, List<NgxDiagnostic> diagnostics) {
    final styles = <String>[];
    final externalStyles = <String>[];
    for (final url in [...m.styleUrls, ...?info?.parsed.styleUrls]) {
      if (externalRuntimeStyles) {
        externalStyles.add(_externalStyleUrl(m, url));
        // It is still compiled for its diagnostics (the development server
        // serves the compiled CSS at the URL).
        _styleUrl(m, url, diagnostics, preprocessedOnly: true);
        continue;
      }
      final css = _styleUrl(m, url, diagnostics);
      if (css != null) styles.add(css);
    }
    // Inline styles in `inlineStyleLanguage` (Angular CLI: each is
    // preprocessed with the containing file's directory as base, identified
    // by class name and order).
    final language = stylesheets.options.inlineStyleLanguage;
    for (var i = 0; i < m.styles.length; i++) {
      final offset = i < m.styleOffsets.length ? m.styleOffsets[i] : null;
      final base = offset == null ? null : _literalContentBase(m, offset);
      final css = _inlineStyle(m, m.styles[i], language, m.sourceUnit.path, i, base, diagnostics);
      if (css != null) styles.add(css);
    }
    if (info != null) {
      // `<style>` elements of an external template are always CSS; those of
      // an inline template use `inlineStyleLanguage` (Angular CLI's
      // `transformStylesheet`).
      final templateLanguage = info.filePath != null ? StyleLanguage.css : language;
      var cursor = 0;
      for (var i = 0; i < info.parsed.styles.length; i++) {
        final style = info.parsed.styles[i];
        int? base;
        if (info.filePath == null) {
          // `<style>` content is raw text, so it appears verbatim in the template.
          final at = info.text.indexOf(style, cursor);
          if (at >= 0) {
            base = info.baseOffset + at;
            cursor = at + style.length;
          }
        }
        final css = _inlineStyle(
            m, style, templateLanguage, info.filePath ?? m.sourceUnit.path, m.styles.length + i, base, diagnostics);
        if (css != null) styles.add(css);
      }
    }

    var encapsulation = m.encapsulation;
    if (encapsulation == Encapsulation.shadowDom || encapsulation == Encapsulation.experimentalIsolatedShadowDom) {
      final selector = m.selector;
      final error = selector == null ? null : _checkCustomElementSelectorForErrors(selector);
      if (error != null) {
        diagnostics.add(NgxDiagnostic(m.sourceUnit, m.classInfo.offset, m.classInfo.nameOffset + m.name.length, error,
            code: 'NG2009'));
      }
    }
    var compiled = const <String>[];
    if (styles.isNotEmpty) {
      final namespaced = [for (final s in styles) namespaceCssVariables(s)];
      final values =
          // The names of the keyframes of AngularDart components are global.
          encapsulation == Encapsulation.emulated
              ? compileStyles(namespaced, CONTENT_ATTR, HOST_ATTR, scopeKeyframes: !m.isCompat)
              : namespaced;
      compiled = [
        for (final s in values)
          if (s.trim().isNotEmpty) s
      ];
    }
    if (compiled.isEmpty && externalStyles.isEmpty && encapsulation == Encapsulation.emulated) {
      // No styles: no CSS selectors on the elements.
      encapsulation = Encapsulation.none;
    }
    return _ComponentStyles(compiled, externalStyles, encapsulation);
  }

  /// The CSS of the stylesheet at [url] of [m], compiled if it is a
  /// `.scss`, `.sass` or `.less` file.
  ///
  /// sass_builder compatibility rule (AngularDart apps built with
  /// `sass_builder` reference the CSS it generates next to each non-partial
  /// Sass file): a `.css` URL whose file does not exist is compiled from the
  /// sibling `.scss` (or `.sass`, or `.less`) file with the same name. An existing
  /// `.css` file always wins (unless ngx generated it). Every path probed is recorded as a resource,
  /// so creating the `.css` file or editing the other one invalidates the
  /// component.
  ///
  /// With [preprocessedOnly] (external runtime styles), plain CSS is not read and
  /// the result is only used for diagnostics.
  String? _styleUrl(ComponentMeta m, String url, List<NgxDiagnostic> diagnostics, {bool preprocessedOnly = false}) {
    final path = program.resourcePath(m.sourceUnit, url);
    if (path == null) return preprocessedOnly ? null : _readResource(m, url, diagnostics, template: false);
    final language = StyleLanguage.forPath(path);
    if (language == StyleLanguage.css) {
      if (preprocessedOnly) {
        final existing = program.readFile(path);
        if (existing != null && !isGeneratedCss(existing)) return null;
      }
      final text = program.readResource(path);
      // CSS generated by ngx from a sibling Sass or Less stylesheet (a global
      // stylesheet in web/) is compiled from its source, which may be newer.
      if (text != null && !isGeneratedCss(text)) return _compileStylesheet(m, path, text, diagnostics);
      final base = path.toLowerCase().endsWith('.css') ? path.substring(0, path.length - 4) : path;
      for (final ext in StyleLanguage.preprocessedExtensions) {
        final source = '$base$ext';
        final sibling = program.readResource(source);
        if (sibling != null) return _compileStylesheet(m, source, sibling, diagnostics);
      }
      if (!preprocessedOnly) _missingStyle(m, url, diagnostics);
      return null;
    }
    final text = program.readResource(path);
    if (text == null) {
      _missingStyle(m, url, diagnostics);
      return null;
    }
    return _compileStylesheet(m, path, text, diagnostics);
  }

  void _missingStyle(ComponentMeta m, String url, List<NgxDiagnostic> diagnostics) => diagnostics.add(NgxDiagnostic(
      m.sourceUnit,
      m.classInfo.offset,
      m.classInfo.nameOffset + m.name.length,
      "Could not read style '$url' of ${m.name}",
      code: 'NG2008'));

  /// Compiles the stylesheet file [path] ([text]), recording what it reads.
  String? _compileStylesheet(ComponentMeta m, String path, String text, List<NgxDiagnostic> diagnostics) {
    final result = stylesheets.compileFile(path, text);
    program.resourceReads?.addAll(result.inputs);
    program.resourceMedia?.addAll(result.media);
    for (final d in result.diagnostics) {
      diagnostics.add(d.hasLocation && d.path != null
          ? NgxDiagnostic(m.sourceUnit, d.offset, d.end, d.message,
              isError: d.isError, filePath: d.path, fileText: d.text)
          : NgxDiagnostic(m.sourceUnit, 0, 0, d.message, isError: d.isError, filePath: path, fileText: text));
    }
    return _withSourceMap(result);
  }

  /// The CSS of [result], with its source map inlined as a `data:` URL when
  /// it has one (component stylesheets are inlined into the generated code;
  /// the CLI links a map file instead). ShadowCss keeps the comment.
  static String? _withSourceMap(StylesheetResult result) {
    final css = result.css;
    final map = result.sourceMap;
    if (css == null || map == null) return css;
    return '$css${inlineSourceMapComment(map)}';
  }

  /// Compiles the inline stylesheet [source] of [m] (the [order]th of its
  /// inline styles) in [language]; [base] is the offset of [source] in the
  /// Dart source, when known.
  String? _inlineStyle(ComponentMeta m, String source, StyleLanguage language, String containingFile, int order,
      int? base, List<NgxDiagnostic> diagnostics) {
    final result = stylesheets.compileInline(source,
        containingFile: containingFile, language: language, id: 'class=${m.name}&order=$order');
    program.resourceReads?.addAll(result.inputs);
    program.resourceMedia?.addAll(result.media);
    for (final d in result.diagnostics) {
      if (d.inSource && base != null) {
        diagnostics.add(NgxDiagnostic(m.sourceUnit, base + d.offset, base + d.end, d.message, isError: d.isError));
      } else if (d.path != null) {
        diagnostics.add(NgxDiagnostic(m.sourceUnit, d.offset, d.end, d.message,
            isError: d.isError, filePath: d.path, fileText: d.text));
      } else {
        diagnostics.add(NgxDiagnostic(
            m.sourceUnit, m.classInfo.offset, m.classInfo.nameOffset + m.name.length, d.message,
            isError: d.isError));
      }
    }
    return _withSourceMap(result);
  }

  /// The URL a component links for its external stylesheet [url]: resolved
  /// against the component's library, `package:` URIs mapped to the
  /// `packages/` path development servers serve them at.
  String _externalStyleUrl(ComponentMeta m, String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final resolved = m.library.uri.resolveUri(uri);
    if (resolved.scheme == 'package') return 'packages/${resolved.path}';
    return url;
  }

  /// Port of ngtsc's `checkCustomElementSelectorForErrors`: shadow DOM
  /// components need a valid custom element name as selector.
  static String? _checkCustomElementSelectorForErrors(String selector) {
    // Attribute and class selectors are not checked (not bulletproof, like
    // Angular: `foo[]bar` passes).
    if (selector.contains('.') || (selector.contains('[') && selector.contains(']'))) return null;
    if (!RegExp('^[a-z]').hasMatch(selector)) {
      return 'Selector of a ShadowDom-encapsulated component must start with a lower case letter.';
    }
    if (RegExp('[A-Z]').hasMatch(selector)) {
      return 'Selector of a ShadowDom-encapsulated component must all be in lower case.';
    }
    if (!selector.contains('-')) {
      return 'Selector of a component that uses ViewEncapsulation.ShadowDom must contain a hyphen.';
    }
    return null;
  }

  @override
  DeferUsage? analyzeDeferUsage(ComponentMeta meta, CompilationScope scope) {
    final info = _template(meta, <NgxDiagnostic>[]);
    if (info == null || !info.text.contains('@defer')) return null;
    return defer_usage.analyzeDeferUsage(info.parsed.nodes, scope);
  }

  /// `<ng-content>` selectors of [m], for slot assignment in parents.
  ///
  /// Problems with [m]'s own template are reported when [m] itself is
  /// compiled, not again for every parent using it.
  List<String> contentSelectorsOf(ComponentMeta m) => _template(m, <NgxDiagnostic>[])?.contentSelectors ?? const [];

  @override
  ({String name, bool usesWebTypes})? compileHostBindings(
      DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics) {
    final host = meta.host;
    if (host.properties.isEmpty && host.listeners.isEmpty && host.attributes.isEmpty) return null;
    final compiler = _HostBindingsCompiler(this, meta, diagnostics);
    final name = compiler.compile(out);
    return (name: name, usesWebTypes: compiler.usesWebTypes);
  }

  /// Declared type of a member of [classMeta]'s class (field type, getter or
  /// method return type), or a signal type for signal-initialized fields.
  static String? memberType(ClassMeta classMeta, String name) {
    for (final f in classMeta.classInfo.fields) {
      if (f.name != name || f.isStatic) continue;
      if (f.type != null) return f.type;
      final callee = f.initializerCallee;
      final args = f.initializerTypeArgs;
      if (callee == 'signal' || callee == 'model' || callee == 'model.required' || callee == 'linkedSignal') {
        return args == null ? 'WritableSignal' : 'WritableSignal$args';
      }
      if (callee == 'computed' || callee == 'input' || callee == 'input.required') {
        return args == null ? 'Signal' : 'Signal$args';
      }
      return null;
    }
    for (final mth in classMeta.classInfo.methods) {
      if (mth.name == name && !mth.isStatic && mth.kind != DartMethodKind.setter) return mth.returnType;
    }
    return null;
  }

  /// Declared type of the member a decorator query assigns (field type or
  /// setter parameter type).
  static String? queryMemberType(ClassMeta classMeta, String name) {
    for (final f in classMeta.classInfo.fields) {
      if (f.name == name && !f.isStatic) return f.type;
    }
    for (final m in classMeta.classInfo.methods) {
      if (m.name == name && !m.isStatic && m.kind == DartMethodKind.setter && m.parameters.isNotEmpty) {
        return m.parameters.first.type;
      }
    }
    return null;
  }

  static final RegExp _queryListType = RegExp(r'^(?:[A-Za-z_$][\w$]*\.)?QueryList\s*<(.*)>\??$');

  /// Element type of the `Query<T>` of a decorator query: `X` for
  /// `QueryList<X>` (children) or `X`/`X?` (single result).
  static String queryResultType(ClassMeta classMeta, QueryMeta q) {
    final t = (q.memberType ?? queryMemberType(classMeta, q.propertyName))?.trim();
    if (t == null || t.isEmpty) return 'Object?';
    if (!q.first) {
      // AngularDart list queries are `List<T>` (ngcompiler: no QueryList).
      if (classMeta is DirectiveMeta && classMeta.isCompat) {
        final element = iterableElementType(t.endsWith('?') ? t.substring(0, t.length - 1) : t);
        if (element != null) return element;
      }
      return _queryListType.firstMatch(t)?.group(1)?.trim() ?? 'Object?';
    }
    return t.endsWith('?') ? t.substring(0, t.length - 1) : t;
  }

  /// Statement assigning the results of a decorator query held by
  /// [listCode] (a `QueryList`) to [target].
  static String queryAssign(ClassMeta classMeta, QueryMeta q, String target, String listCode) {
    if (!q.first) {
      if (classMeta is DirectiveMeta && classMeta.isCompat) {
        final t = (q.memberType ?? queryMemberType(classMeta, q.propertyName))?.trim();
        if (t == null || !_queryListType.hasMatch(t)) return '$target = $listCode.toList();';
      }
      return '$target = $listCode;';
    }
    final t = (q.memberType ?? queryMemberType(classMeta, q.propertyName))?.trim();
    final nullable = t == null || t.endsWith('?') || t == 'dynamic' || t == 'Object?';
    if (nullable) return '$target = $listCode.firstOrNull;';
    // A non-nullable member keeps its previous value when nothing matches
    // (Angular assigns `undefined`).
    return '{ final v = $listCode.firstOrNull; if (v != null) $target = v; }';
  }

  @override
  String? compileContentQueries(DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics) {
    final queries = meta.contentQueries;
    if (queries.isEmpty) return null;
    final name = '_${meta.name}\$contentQuery';
    for (final q in queries) {
      if (q.propertyName.startsWith('_')) {
        diagnostics.add(NgxDiagnostic(
            meta.sourceUnit,
            meta.classInfo.offset,
            meta.classInfo.end,
            "Query '${q.propertyName}' of ${meta.name} must be a public member: "
            'ngx generates the code assigning it in a separate library',
            code: 'NGX0003'));
      }
    }
    out.block(
        'ngx.Query<Object?> ${name}Create(int index, ${meta.typeName} instance, '
        'void Function(List<Object?> out) collect, ngx.View view)', () {
      out.block('switch (index)', () {
        for (var i = 0; i < queries.length; i++) {
          final q = queries[i];
          if (q.propertyName.startsWith('_')) continue;
          final type = q.isSignal ? 'Object?' : queryResultType(meta, q);
          final distinct = q.emitDistinctChangesOnly ? '' : ', emitDistinctChangesOnly: false';
          out.line('case $i:');
          out.line('  final q = ngx.Query<$type>(collect$distinct);');
          if (q.isSignal) out.line('  ngx.bindQuerySignal(instance.${q.propertyName}, q, view);');
          out.line('  return q;');
        }
      });
      out.line("throw RangeError.index(index, const <Object?>[], 'index');");
    });
    out.block('void ${name}Refresh(int index, ${meta.typeName} instance, ngx.Query<Object?> query)', () {
      out.block('switch (index)', () {
        for (var i = 0; i < queries.length; i++) {
          final q = queries[i];
          if (q.isSignal || q.propertyName.startsWith('_')) continue;
          final type = queryResultType(meta, q);
          out.line('case $i:');
          out.line('  final q = query as ngx.Query<$type>;');
          out.line('  if (q.refresh()) ${queryAssign(meta, q, 'instance.${q.propertyName}', 'q.list')}');
        }
      });
    });
    out.blank();
    return name;
  }

  static bool isWritableSignalMember(ClassMeta classMeta, String name) {
    final type = memberType(classMeta, name);
    if (type == null) return false;
    return (type.startsWith('WritableSignal') || type.startsWith('ModelSignal')) && !type.trimRight().endsWith('?');
  }

  static bool isPlainMember(ClassMeta classMeta, String name) {
    final type = memberType(classMeta, name);
    if (type == null) return false;
    return !(type.startsWith('WritableSignal') ||
        type.startsWith('ModelSignal') ||
        type.startsWith('Signal') ||
        type.startsWith('InputSignal') ||
        type == 'dynamic' ||
        type == 'Object' ||
        type == 'Object?');
  }
}

// ---------------------------------------------------------------------------
// Per-component compilation
// ---------------------------------------------------------------------------

/// Whether the library declaring the AngularDart class [meta] is on
/// package:web: it imports package:web, or the package:web fork of AngularDart
/// (ngx_dart, whose compiler types element references and events as their
/// package:web classes).
bool _usesPackageWeb(DirectiveMeta meta) => meta.library.info.directives.any((d) =>
    d.kind == DartDirectiveKind.import &&
    (d.uri.startsWith('package:web/') || d.uri.startsWith('package:ngx_next/compat/ngx_')));

class _Component {
  /// See [_usesPackageWeb].
  late final bool usesPackageWeb = _usesPackageWeb(meta);

  /// Whether the generated code names `package:web` types (`ngxw.`).
  bool usesWebTypes = false;

  _Component(this.gen, this.meta, this.id, this.scope, this.info, this.diagnostics) {
    for (final entry in scope.directives) {
      final selector = entry.meta.selector;
      if (selector == null || selector.isEmpty) continue;
      matcher.addSelectables(CssSelector.parse(selector, angularDart: entry.meta.isCompat), entry);
    }
    for (var i = 0; i < scope.directives.length; i++) {
      _order[scope.directives[i]] = i;
    }
  }

  final ViewGenerator gen;
  final ComponentMeta meta;
  final String id;
  final CompilationScope scope;
  final _TemplateInfo? info;
  final List<NgxDiagnostic> diagnostics;
  final SelectorMatcher<ScopeEntry<DirectiveMeta>> matcher = SelectorMatcher<ScopeEntry<DirectiveMeta>>();
  final Map<ScopeEntry<DirectiveMeta>, int> _order = {};
  final List<_View> views = [];
  late final _View rootView;
  final _I18nState i18nState = _I18nState();

  /// AngularDart `exports`: the names (and import prefixes) templates read
  /// directly. The component class is implicitly exported (ngcompiler
  /// `compile_metadata.dart`).
  late final Set<String> exports = {
    if (meta.isCompat) ...[
      meta.name,
      for (final e in meta.exports)
        switch (e) {
          Identifier(:final String prefix) => prefix,
          Identifier(:final name) => name,
          PropertyAccess(target: Identifier(name: final p)) => p,
          _ => '',
        },
    ],
  }..remove('');

  // ----- queries -----
  /// Every query of this template: the component's view queries and the
  /// content queries of each directive instance declared in it.
  final List<_QueryDef> queries = [];

  /// AngularDart: the fields of the component view with the pure pipes of the
  /// template, by name.
  final Map<String, String> sharedPipes = {};

  /// The component's view queries (active on every node of the template).
  final List<_QueryDef> viewQueries = [];

  /// Content queries whose host is being generated (active on its content).
  final List<_QueryDef> activeContentQueries = [];

  /// Hosts enclosing the node being generated, outermost first.
  final List<_Ancestor> ancestors = [];

  int _hostIds = 0;
  int nextHostId() => _hostIds++;

  _QueryDef addQuery(QueryMeta meta, _View owner, String field, String type,
      {int? hostId, ScopeEntry<DirectiveMeta>? directive}) {
    final q = _QueryDef(queries.length, meta, owner, field, type, hostId: hostId, directive: directive);
    queries.add(q);
    return q;
  }

  String get className => meta.typeName;

  /// Type parameters of a generic component (`<T extends Object>`), declared
  /// by every view of its template, as Angular's type-check block is generic
  /// over them: the views read the instance with the type arguments it was
  /// created with (see the component's type constructor). Empty otherwise.
  late final String typeParameters = meta.classInfo.typeParameters?.trim() ?? '';

  /// Type arguments matching [typeParameters] (`<T>`), empty when not generic.
  late final String typeArguments =
      typeParameters.isEmpty ? '' : '<${parseTypeParameters(typeParameters)!.map((p) => p.name).join(', ')}>';

  /// Static type of the component instance in its views.
  String get ctxType => typeArguments.isEmpty ? className : '${meta.name}$typeArguments';

  void diagnostic(int start, int end, String message, {bool isError = true, String? code}) {
    final i = info;
    if (i != null && i.filePath != null) {
      diagnostics.add(NgxDiagnostic(meta.sourceUnit, start, end, message,
          isError: isError, code: code, filePath: i.filePath, fileText: i.text));
    } else if (i != null) {
      final (s, e) = i.sourceRange(meta, start, end);
      diagnostics.add(NgxDiagnostic(meta.sourceUnit, s, e, message, isError: isError, code: code));
    } else {
      final base = meta.classInfo.offset;
      diagnostics.add(NgxDiagnostic(meta.sourceUnit, base + start, base + end, message, isError: isError, code: code));
    }
  }

  late final CertainTypes certainTypes = CertainTypes(gen.program);

  /// The expressions whose types are checked: an expression may be translated
  /// more than once.
  final Set<e.AST> _typeChecked = Set.identity();

  void errorAt(ParseSourceSpan span, String message, {String? code}) =>
      diagnostic(span.start.offset, span.end.offset, message, code: code);

  /// [code] annotated with the template range [start, end) it is generated
  /// from (see `ngx/source_spans.dart`), so that Dart diagnostics in it map
  /// back to the template.
  String spanned(String code, int start, int end) {
    final recorder = gen.sourceSpans;
    final i = info;
    if (recorder == null || i == null || end <= start || code.isEmpty) return code;
    return recorder.wrap(code, i.spanTarget(meta, start, end));
  }

  /// [code] annotated with [span] (see [spanned]).
  String spannedAt(String code, ParseSourceSpan span) => spanned(code, span.start.offset, span.end.offset);

  /// AngularDart: how many of the [directives] of an element come before its
  /// [component] in `directives:`. They are created before it, and their
  /// hooks run before its hooks.
  int directivesBefore(
      ScopeEntry<DirectiveMeta>? component, List<ScopeEntry<DirectiveMeta>> directives) {
    if (!meta.isCompat || component == null || directives.any((d) => d.isHostDirective)) return 0;
    return directives.where((d) => _order[d]! < _order[component]!).length;
  }

  /// Directives matching [node], component first, then in scope order
  /// (Angular's directive matching order).
  List<ScopeEntry<DirectiveMeta>> match(t.Node node) {
    final found = <ScopeEntry<DirectiveMeta>>{};
    matcher.match(createCssSelectorFromNode(node), (_, entry) => found.add(entry));
    final list = found.toList()
      ..sort((a, b) {
        // ngcompiler keeps the order of `directives:`.
        if (meta.isCompat) return _order[a]! - _order[b]!;
        final ac = a.meta.isComponent ? 0 : 1;
        final bc = b.meta.isComponent ? 0 : 1;
        if (ac != bc) return ac - bc;
        return _order[a]! - _order[b]!;
      });
    for (final entry in list) {
      _used.add(entry.meta);
    }
    return list;
  }

  /// The host directives of [component] and those of [directives] (the
  /// directives matching [node]), in application order: each directive is
  /// applied once (port of the runtime's `resolveHostDirectives`).
  (List<ScopeEntry<DirectiveMeta>>, List<ScopeEntry<DirectiveMeta>>) hostDirectivesOf(
      t.Node node, ScopeEntry<DirectiveMeta>? component, List<ScopeEntry<DirectiveMeta>> directives) {
    final matched = [if (component != null) component, ...directives];
    if (matched.every((d) => d.hostDirectives.isEmpty)) return (const [], const []);
    final entries = Map<DartClassInfo, HostDirectiveEntry>.identity();
    for (final d in matched) {
      for (final h in d.hostDirectives) {
        entries.putIfAbsent(h.use.meta.classInfo, () => h);
      }
    }
    final groups = dedupeHostDirectives(
      [for (final d in matched) d.meta],
      [
        for (final d in matched) [for (final h in d.hostDirectives) h.use],
      ],
      (conflict) {
        final span = switch (node) {
          t.Element(:final startSourceSpan) => startSourceSpan,
          t.Template(:final startSourceSpan) => startSourceSpan,
          _ => node.sourceSpan,
        };
        errorAt(span, conflict.message, code: 'NG8024');
      },
    );
    final lists = [
      for (final g in groups) [for (final u in g) entries[u.meta.classInfo]!.toMatch(u)],
    ];
    return (
      component == null ? const [] : lists.first,
      [for (final l in component == null ? lists : lists.skip(1)) ...l],
    );
  }

  /// Directives and pipes the template uses (NG8113).
  final Set<ClassMeta> _used = {};

  /// Runs the checks of `extended_diagnostics.dart`. Called after [compile],
  /// which records the directives and pipes used.
  void runExtendedChecks(List<t.Node> nodes) {
    final options = gen.extendedDiagnostics;
    extended.runExtendedChecks(nodes, options, _ExtendedCheckContext(this));
    final category = options.categoryOf(ExtendedDiagnostic.unusedStandaloneImports);
    final listOffset = meta.importsOffset;
    if (meta.isCompat || listOffset == null || category == DiagnosticCategory.suppress) return;

    // Entries naming a constant list are not reported: it may be shared.
    final unused = <(ConstExpr, String)>[];
    final usedEntries = <ConstExpr>{};
    for (final entry in <ScopeEntry<ClassMeta>>[...scope.directives, ...scope.pipes.values]) {
      final expr = entry.importExpr;
      if (expr == null || usedEntries.contains(expr)) continue;
      unused.removeWhere((u) => identical(u.$1, expr));
      _used.contains(entry.meta) ? usedEntries.add(expr) : unused.add((expr, entry.meta.name));
    }
    if (unused.isEmpty) return;
    void report(int start, int end, String message) => diagnostics.add(NgxDiagnostic(
        meta.sourceUnit, start, end, message,
        isError: category == DiagnosticCategory.error, code: ExtendedDiagnostic.unusedStandaloneImports.code));
    final label =
        unused.length == meta.imports.length ? importsLabelOffset(meta.sourceUnit.source, listOffset) : null;
    if (label != null) {
      report(label, label + 'imports'.length, 'All imports are unused');
      return;
    }
    for (final (expr, name) in unused) {
      report(expr.offset, expr.end, '$name is not used within the template of ${meta.name}');
    }
  }

  /// Port of `checkTemplateElementEvent`: the events that look like a
  /// misspelled output (NG8030, when `strictUnclaimedEventNames` is set).
  void checkUnclaimedEvent(t.Node node, t.BoundEvent ev, _Host host) {
    if (!gen.extendedDiagnostics.strictUnclaimedEventNames ||
        meta.isCompat ||
        node is! t.Element ||
        meta.schemas.contains(NO_ERRORS_SCHEMA) ||
        (meta.schemas.contains(CUSTOM_ELEMENTS_SCHEMA) && host.component == null) ||
        ev.type != e.ParsedEventType.Regular ||
        host.all.isEmpty) {
      return;
    }
    final name = ev.name;
    if (!_unclaimedEventCandidate.hasMatch(name) ||
        !name.contains(RegExp('[A-Z]')) ||
        gen._registry.isKnownEventOfAnyElement(name)) {
      return;
    }
    errorAt(
        ev.keySpan,
        "Event '$name' is not emitted by any directive applied to '${node.name}' and it isn't a known native DOM event."
        "\n1. If '$name' is an output of a directive, make sure the directive is applied to the element and check the "
        "output's name for typos."
        "\n2. If you're listening to a custom event dispatched by a descendant element, dash-separated event names "
        "(e.g. 'my-event') are exempt from this check."
        "\n3. To disable this check entirely, set 'strictUnclaimedEventNames' to false or remove it from ngx.json.",
        code: 'NG8030');
  }

  /// The message of `checkTemplateElementProperty`.
  String unknownPropertyMessage(String name, String tagName) {
    final tag = tagName.startsWith(':') ? tagName.substring(tagName.indexOf(':', 1) + 1) : tagName;
    final message = "Can't bind to '$name' since it isn't a known property of '$tag'.";
    const any = "To allow any property add 'noErrorsSchema' to the '@Component.schemas' of this component.";
    if (tag.startsWith('ng-')) {
      return "$message\n1. If '$name' is an Angular directive, then add 'CommonModule' to the '@Component.imports' of "
          'this component.\n2. $any';
    }
    if (!tag.contains('-')) return message;
    return "$message\n1. If '$tag' is an Angular component and it has '$name' input, then verify that it is included in "
        "the '@Component.imports' of this component."
        "\n2. If '$tag' is a Web Component then add 'customElementsSchema' to the '@Component.schemas' of this component "
        'to suppress this message.\n3. $any';
  }

  static final RegExp _unclaimedEventCandidate = RegExp(r'^[a-zA-Z][a-zA-Z0-9$_]*$');

  /// Reports the problems of the bindings of [node] with the directives of
  /// [host].
  void checkHost(t.Node node, _Host host) {
    _checkRequiredInputs(node, host);
    _checkFormField(node, host);
  }

  /// Port of the `checkUnsupportedFieldBindings` calls of ngtsc's
  /// `TcbNativeFieldOp` and `TcbDirectiveInputsOp`: the `[formField]`
  /// directive sets the state of the control, which cannot also be bound.
  void _checkFormField(t.Node node, _Host host) {
    if (!host.all.any((d) => d.meta.name == 'FormField' && MetadataExtractor.isFrameworkLibrary(d.meta.library.uri))) return;
    final (inputs, attributes) = switch (node) {
      t.Element() => (node.inputs, node.attributes),
      t.Template() => (node.inputs, node.attributes),
      _ => (const <t.BoundAttribute>[], const <t.TextAttribute>[]),
    };
    if (!inputs.any((i) => i.type == e.BindingType.Property && i.name == 'formField')) return;
    final Set<String> unsupported;
    if (host.all.any((d) => d.meta.inputs.any((i) =>
        i.kind == InputKind.model && (i.bindingPropertyName == 'value' || i.bindingPropertyName == 'checked')))) {
      unsupported = {..._formControlInputs, 'value', 'checked'};
    } else if (node is t.Element &&
        const {'input', 'select', 'textarea'}.contains(node.name) &&
        !host.all.any((d) => const ['writeValue', 'registerOnChange', 'registerOnTouched']
            .every(d.meta.instanceMethods.containsKey))) {
      unsupported = {..._formControlInputs, 'value', 'checked', 'maxlength', 'minlength'};
      if (node.name == 'input') {
        String? type;
        for (final a in attributes) {
          if (a.name == 'type') type = a.value;
        }
        if (type == 'radio') unsupported.remove('value');
        final dynamicType = type == null &&
            inputs.any((i) =>
                (i.type == e.BindingType.Property || i.type == e.BindingType.Attribute) && i.name == 'type');
        if (dynamicType || const {'date', 'time', 'month', 'week', 'datetime-local'}.contains(type)) {
          unsupported.removeAll(const ['min', 'max']);
        }
      }
    } else {
      return;
    }
    for (final input in inputs) {
      final name = switch (input.type) {
        e.BindingType.Property when unsupported.contains(input.name) => '[${input.name}]',
        e.BindingType.Attribute when unsupported.contains(input.name.toLowerCase()) => '[attr.${input.name}]',
        e.BindingType.TwoWay when unsupported.contains(input.name) => '[(${input.name})]',
        _ => null,
      };
      if (name == null) continue;
      errorAt(input.sourceSpan, "Binding to '$name' is not allowed on nodes using the '[formField]' directive",
          code: 'NG8022');
    }
    for (final a in attributes) {
      if (!unsupported.contains(a.name.toLowerCase())) continue;
      errorAt(a.sourceSpan, "Setting the '${a.name}' attribute is not allowed on nodes using the '[formField]' directive",
          code: 'NG8022');
    }
  }

  /// Names of the state inputs of custom controls (`FormUiControl`).
  static const _formControlInputs = {
    'errors', 'dirty', 'disabled', 'disabledReasons', 'hidden', 'invalid', 'name', 'pending', //
    'readonly', 'touched', 'max', 'maxLength', 'min', 'minLength', 'pattern', 'required',
  };

  /// Reports the required inputs of the directives of [host] that are not
  /// bound (Angular's `missingRequiredInputs`).
  void _checkRequiredInputs(t.Node node, _Host host) {
    Set<String>? bound;
    for (final d in host.all) {
      List<String>? missing;
      for (final input in d.meta.inputs) {
        if (!input.required || (bound ??= boundInputNames(node)).contains(input.bindingPropertyName)) continue;
        (missing ??= []).add("'${input.bindingPropertyName}'");
      }
      if (missing == null) continue;
      final span = tagNameSpan(node);
      diagnostic(
          span.start,
          span.end,
          'Required input${missing.length == 1 ? '' : 's'} ${missing.join(', ')} from '
          '${d.meta.isComponent ? 'component' : 'directive'} ${d.meta.name} must be specified.',
          code: 'NG8008');
    }
  }

  void compile(List<t.Node> nodes) {
    _collectDeferTriggerReferences(nodes);
    rootView = _View(this, '_${meta.name}View', null, _ViewKind.component);
    views.add(rootView);
    rootView._declareViewQueries();
    rootView.build(nodes, _HostParent());
    _emitTypeCtors();
    _i18nEmit();
  }

  // ----- type inference (Angular's type constructors) -----

  /// Locals resolved while translating, innermost recording last.
  final List<Set<_Local>> _localUses = [];

  /// Runs [translate] and returns the template locals it resolved.
  Set<_Local> recordLocals(void Function() translate) {
    final uses = <_Local>{};
    _localUses.add(uses);
    try {
      translate();
    } finally {
      _localUses.removeLast();
    }
    return uses;
  }

  /// Generic directives and components of the template whose type
  /// arguments are inferred, in creation order.
  final List<_TypeCtorSite> typeCtorSites = [];

  /// The sites whose inferred type the type of [local] depends on.
  Set<_TypeCtorSite> _localDeps(_Local local, [Set<_Local>? visiting]) {
    final cached = local._deps;
    if (cached != null) return cached;
    final seen = visiting ?? <_Local>{};
    if (!seen.add(local)) return const {};
    final deps = <_TypeCtorSite>{if (local.site != null) local.site!};
    for (final u in local.uses) {
      deps.addAll(_localDeps(u, seen));
    }
    return local._deps = deps;
  }

  /// Emits the type constructor call of every site (`late final _tcN =
  /// Dir.NgTypeCtor(input: false ? expr.ngxWitness : null, ...)`).
  ///
  /// An expression whose type depends on the directive being inferred
  /// (`<cmp #ref [a]="ref.x">`, directly or through other inferred
  /// directives, `@let`s and template variables) would make Dart's inference
  /// of the generated fields circular: like Angular's
  /// `TcbDirectiveCtorCircularFallbackOp`, which infers such references with
  /// the directive's widest type, the type constructor then ignores that
  /// expression (it is still type-checked where it is assigned).
  void _emitTypeCtors() {
    Set<_TypeCtorSite> argDeps(_TypeCtorArg a) => {for (final l in a.uses) ..._localDeps(l)};
    bool reaches(Set<_TypeCtorSite> from, _TypeCtorSite target) {
      final seen = <_TypeCtorSite>{};
      final stack = [...from];
      while (stack.isNotEmpty) {
        final s = stack.removeLast();
        if (identical(s, target)) return true;
        if (!seen.add(s)) continue;
        for (final a in s.args.values) {
          stack.addAll(argDeps(a));
        }
      }
      return false;
    }

    for (final site in typeCtorSites) {
      site.args.removeWhere((_, a) => reaches(argDeps(a), site));
    }
    for (final site in typeCtorSites) {
      final args = [
        for (final e in site.args.entries) '${e.key}: false ? (${e.value.code}).ngxWitness : null',
      ];
      site.view.fields.add('late final ${site.field} = '
          '${site.entry.typeCtorRef}${site.typeArguments ?? ''}(${args.join(', ')});');
    }
  }

  int _viewCounter = 0;

  /// Names referenced by `@defer` DOM triggers (`on hover(name)` etc.): the
  /// elements carrying such references keep their native node in a field.
  final Set<String> deferTriggerReferences = {};

  void _collectDeferTriggerReferences(List<t.Node> nodes) {
    for (final n in nodes) {
      if (n is t.DeferredBlock) {
        for (final triggers in [n.triggers, n.prefetchTriggers]) {
          for (final name in [
            triggers.hover?.reference,
            triggers.interaction?.reference,
            triggers.viewport?.reference
          ]) {
            if (name != null) deferTriggerReferences.add(name);
          }
        }
      }
      for (final children in ViewGenerator._childLists(n)) {
        _collectDeferTriggerReferences(children);
      }
    }
  }

  _View newView(_View parent, String suffix, _ViewKind kind) {
    final v = _View(this, '_${meta.name}${suffix}${_viewCounter++}', parent, kind);
    views.add(v);
    return v;
  }

  void emit(CodeWriter out) {
    for (final v in views) {
      if (v.isStatic) {
        v._emitStatic(out);
      } else {
        v.emit(out);
      }
      out.blank();
    }
  }
}

class _ExtendedCheckContext implements ExtendedCheckContext {
  _ExtendedCheckContext(this._component);
  final _Component _component;

  @override
  DirectiveMeta get component => _component.meta;

  @override
  bool get preserveWhitespaces => _component.meta.preserveWhitespaces;

  @override
  List<DirectiveMeta> directivesOf(t.Node node) => [
        for (final d in _component.match(node)) ...[
          d.meta,
          for (final h in d.hostDirectives) h.use.meta.exposing(h.use.inputs, h.use.outputs),
        ],
      ];

  @override
  List<String> contentSelectorsOf(DirectiveMeta component) =>
      component is ComponentMeta ? _component.gen.contentSelectorsOf(component) : const [];

  @override
  void report(ExtendedDiagnostic check, int start, int end, String message) => _component.diagnostic(
      start, end, message,
      isError: _component.gen.extendedDiagnostics.categoryOf(check) == DiagnosticCategory.error, code: check.code);
}

enum _ViewKind { component, embedded, forItem, template, boundaryError }

/// Whether [name] is an ARIA attribute (Angular's `isAriaAttribute`).
bool isAriaAttribute(String name) => name.startsWith('aria-') && name.length > 5;

/// A template-local name (reference, template variable, `@let`, `@if`
/// alias, `@for` item) declared by a view.
class _Local {
  _Local(this.code, {this.relocate, this.site, this.let, this.isReference = false, this.source});

  /// Code reading it from the declaring view.
  final String code;

  /// Builds the code reading it from another view, given the path to the
  /// declaring view (`declaration.` repeated), for code that is not a
  /// member of the declaring view; null: the path followed by [code].
  final String Function(String path)? relocate;

  /// The `@let` declaration this local is.
  final t.LetDeclaration? let;

  /// Whether this local is a template reference (`#ref`).
  final bool isReference;

  /// The expression giving its value, with the view evaluating it; for the
  /// item of a `@for`, the one giving the collection ([isItem]).
  final ({e.AST ast, _View view, bool isItem})? source;

  /// The inferred directive whose type this local's type is (a reference
  /// to it) or depends on (a variable of its template context).
  _TypeCtorSite? site;

  /// Locals of the expression this local's type is inferred from (`@let`,
  /// `@if` alias, `@for` item).
  final Set<_Local> uses = {};

  Set<_TypeCtorSite>? _deps;

  String at(String path) => relocate == null ? '$path$code' : relocate!(path);
}

/// How a template guard narrows the reads of a path in a template.
sealed class _Narrowing {
  const _Narrowing();

  /// [code] (reading the path from [view]) narrowed.
  String apply(String code, _View view);
}

/// `'binding'` guards and `@if`: the path is non-null.
final class _NonNullNarrowing extends _Narrowing {
  const _NonNullNarrowing();
  @override
  String apply(String code, _View view) => '$code!';
}

/// `ngTemplateGuard_<input>(dir, value)`: the path has the guard's return
/// type.
final class _GuardNarrowing extends _Narrowing {
  const _GuardNarrowing(this.guard, this.owner, this.directiveField);

  /// `<Directive>.ngTemplateGuard_<input>`.
  final String guard;

  /// The view holding the directive instance in [directiveField].
  final _View owner;
  final String directiveField;

  @override
  String apply(String code, _View view) => '$guard(${view.pathTo(owner)}$directiveField, $code)';
}

/// A generic directive or component instance whose type arguments are
/// inferred from the expressions bound to its inputs.
class _TypeCtorSite {
  _TypeCtorSite(this.view, this.entry, this.field, {this.typeArguments});
  final _View view;
  final ScopeEntry<DirectiveMeta> entry;

  /// Field holding the type constructor's result: the factory creating the
  /// instance with the inferred type arguments.
  final String field;

  /// The type arguments given by AngularDart's `directiveTypes:` (then
  /// nothing is inferred), or null.
  final String? typeArguments;

  /// Type constructor parameter → witness expression.
  final Map<String, _TypeCtorArg> args = {};

  /// Records [code], bound to input [input] (locals [uses]); the first
  /// binding of an input wins (Angular's `genericInputs`).
  void bind(InputMeta input, String code, Set<_Local> uses) {
    if (typeArguments != null) return;
    for (final p in entry.meta.typeCtorInputs) {
      if (!identical(p.input, input)) continue;
      args.putIfAbsent(p.parameter, () => _TypeCtorArg(code, uses));
      if (p.boundType != null) args.putIfAbsent(p.boundParameter, () => _TypeCtorArg(code, uses));
    }
  }
}

class _TypeCtorArg {
  _TypeCtorArg(this.code, this.uses);
  final String code;
  final Set<_Local> uses;
}

// ---------------------------------------------------------------------------
// Node parents (where created nodes go)
// ---------------------------------------------------------------------------

abstract class _Parent {
  /// Statement attaching [node].
  String append(String node);

  /// The native node [append] appends children to, when it only does that:
  /// generated creation instructions then attach the nodes they create.
  String? get native => null;

  /// Expression projecting slot [slot] of the component reached by [cv];
  /// evaluates to true when something was projected.
  String project(String cv, int slot);
}

/// Root of a component view: the host element.
class _HostParent extends _Parent {
  @override
  String append(String node) => 'nr.appendChild(host, $node);';
  @override
  String get native => 'host';
  @override
  String project(String cv, int slot) => '$cv.project(host, $slot)';
}

class _ElementParent extends _Parent {
  _ElementParent(this.element);
  final String element;
  @override
  String append(String node) => 'nr.appendChild($element, $node);';
  @override
  String get native => element;
  @override
  String project(String cv, int slot) => '$cv.project($element, $slot)';
}

/// Root of an embedded view.
class _RootParent extends _Parent {
  @override
  String append(String node) => 'root($node);';
  @override
  String project(String cv, int slot) => 'rootProjection($cv, $slot)';
}

/// Content projected into a slot of a child component.
class _SlotParent extends _Parent {
  _SlotParent(this.slot);
  final String slot;
  @override
  String append(String node) => '$slot.add($node);';
  @override
  String project(String cv, int slot) => 'ngx.addProjected(${this.slot}, $cv.projectedNodes($slot))';
}

/// Content of a child component that no slot selects: created, not attached.
class _DetachedParent extends _Parent {
  @override
  String append(String node) => '';
  @override
  String project(String cv, int slot) => 'false';
}

/// The places of the branches of a control flow block whose branches are
/// projected into different slots.
class _BranchParent extends _Parent {
  _BranchParent(this.branches);
  final List<_Parent> branches;
  @override
  String append(String node) => branches.first.append(node);
  @override
  String project(String cv, int slot) => throw UnsupportedError('a block projects nothing');
}

/// AngularDart: an `<ng-container>` in the content of a child component,
/// whose children are projected one by one (ngcompiler
/// `_ParseContext.forContainer`).
class _ProjectedContainerParent extends _Parent {
  _ProjectedContainerParent(this.anchorParent, this.parentFor);

  /// The place of the anchor of the container.
  final _Parent anchorParent;
  final _Parent Function(t.Node child) parentFor;

  @override
  String append(String node) => anchorParent.append(node);
  @override
  String project(String cv, int slot) => anchorParent.project(cv, slot);
}

/// Content of a child component with Shadow DOM encapsulation: attached to
/// the component's host element, where the native `<slot>`s of its shadow
/// root distribute it, and added to the projection slot that selects it (if
/// any), whose `<ng-content>` moves it into the shadow tree. Angular's
/// `getClosestRElement` only returns null (no insertion) for the content of
/// Emulated and None components.
class _ShadowContentParent extends _Parent {
  _ShadowContentParent(this.host, this.slot);

  /// The host element of the component.
  final String host;

  /// The projection slot selecting the content, or null.
  final String? slot;

  @override
  String append(String node) {
    final s = slot;
    if (s == null) return 'nr.appendChild($host, $node);';
    // [node] is a local or a creation expression (text), evaluated once.
    final ref = _View._isIdentifier(node) ? node : '$s.last';
    return '$s.add($node); nr.appendChild($host, $ref);';
  }

  @override
  String project(String cv, int slot) {
    final s = this.slot;
    final attach = '$cv.project($host, $slot)';
    return s == null ? attach : '($attach && ngx.addProjected($s, $cv.projectedNodes($slot)))';
  }
}

// ---------------------------------------------------------------------------
// Views
// ---------------------------------------------------------------------------

class _View {
  /// Cached tear-offs of component methods read by bindings (see
  /// [ExpressionScope.methodTearOff]).
  final Map<String, String> tearOffs = {};

  _View(this.comp, this.className, this.parent, this.kind);

  final _Component comp;
  final String className;
  final _View? parent;
  final _ViewKind kind;

  /// The view class with the component's type arguments (see
  /// [_Component.typeParameters]).
  String get typeName => '$className${comp.typeArguments}';

  final List<String> fields = [];
  final CodeWriter create = CodeWriter();
  final CodeWriter update = CodeWriter();
  final List<String> extraMembers = [];

  /// Members written at emission, once every view is built.
  final List<String Function()> lateMembers = [];

  /// Whether this view is only created by branch factories
  /// ([_branchFactory]).
  bool _branchFactoryView = false;

  /// The body of `createView()`.
  late final String _createBody = () {
    final out = CodeWriter()..raw(create.toString());
    _emitQueryCreationEpilogue(out);
    return out.toString();
  }();

  /// Creation statements a static view may contain (see [isStatic]).
  static final _staticLine =
      RegExp(r'^(final e\d+ = )?(appendElement|appendElementWithAttributes|appendText)\(nr, |^root\(e\d+\);$');

  /// Whether this view only creates static nodes (elements with static
  /// attributes and text): it is then a [StaticEmbeddedView] running a
  /// creation function instead of a class of its own (Angular's template
  /// functions), as the `@else` / `@empty` / `@case` blocks of static
  /// content often are.
  late final bool isStatic = kind == _ViewKind.embedded &&
      _branchFactoryView &&
      !comp.meta.isCompat &&
      fields.isEmpty &&
      extraMembers.isEmpty &&
      lateMembers.isEmpty &&
      implicitChanged.isEmpty &&
      updatePrologue.isEmpty &&
      _compatDestroyOrder.isEmpty &&
      update.toString().trim().isEmpty &&
      _createBody.split('\n').where((l) => l.trim().isNotEmpty).every((l) => _staticLine.hasMatch(l.trim()));

  /// Emits the creation function of a static view (see [isStatic]).
  void _emitStatic(CodeWriter out) {
    out.block('void $className(ngx.StaticEmbeddedView view, ngx.Renderer nr)', () {
      for (final l in _createBody.split('\n')) {
        final line = l.trim();
        if (line.isEmpty) continue;
        out.line(line.startsWith('final ') ? line.replaceFirst(' = ', ' = view.') : 'view.$line');
      }
    });
  }

  /// Template names visible in this view → code relative to `this`.
  final Map<String, _Local> locals = {};

  /// Template guards narrowing reads in this view and the views it declares
  /// (path key, see [ExpressionTranslator.pathKey] → narrowing).
  final Map<String, _Narrowing> narrowings = {};

  /// The narrowing of [key] in effect in this view.
  _Narrowing? narrowingOf(String key) {
    for (_View? v = this; v != null; v = v.parent) {
      final n = v.narrowings[key];
      if (n != null) return n;
    }
    return null;
  }

  bool get hasNarrowings {
    for (_View? v = this; v != null; v = v.parent) {
      if (v.narrowings.isNotEmpty) return true;
    }
    return false;
  }

  /// `declaration.` repeated to reach [owner] (an ancestor) from this view.
  String pathTo(_View owner) {
    final b = StringBuffer();
    for (var v = this; !identical(v, owner); v = v.parent!) {
      b.write('declaration.');
    }
    return b.toString();
  }

  /// Code (relative to the declaration view) of the injector embedded views
  /// of this view use, when not the declaration's own `injector`.
  String? injectorOverride;

  /// Header line of `implicitChanged()` etc. (for @for views).
  final List<String> implicitChanged = [];

  /// First statements of updateView (refreshing aliases).
  final List<String> updatePrologue = [];

  /// Query matches and embedded-view containers of this view, in document
  /// order (see `_qc<id>` collectors).
  final List<_QEntry> queryEntries = [];
  final Map<int, bool> _participation = {};
  final Map<String, String> _queryNatives = {};

  /// The refresh statements of the content / view queries declared by
  /// this view, in declaration order. Static queries are resolved at the end
  /// of the creation pass, the others by `refreshContentQueries()` /
  /// `refreshViewQueries()`.
  final List<_QueryRefresh> _contentQueryRefresh = [];
  final List<_QueryRefresh> _viewQueryRefresh = [];

  /// Whether [r] is static. As in ngcompiler (`CompileQuery._isStatic`),
  /// the queries of AngularDart directives and components none of whose
  /// results can be in nested views (`<template>`s, `*ngIf`...) are static:
  /// set before the first change detection.
  bool _isStaticQuery(_QueryRefresh r) =>
      r.query.meta.isStatic ||
      (r.compat && !_queryNestedViews(r.query));

  /// Whether the results of [q] (the first one, of a single query) come from
  /// nested views.
  bool _queryNestedViews(_QueryDef q) {
    for (final e in queryEntries) {
      switch (e) {
        case _QMatch():
          if (q.meta.first && e.values.containsKey(q.id)) return false;
        case _QViews():
          if (e.views.any((v) => v.participates(q))) return true;
      }
    }
    return false;
  }

  Iterable<String> _queryRefresh(List<_QueryRefresh> refresh, {required bool static}) => [
        for (final r in refresh)
          // A single query of AngularDart that no node can match leaves its
          // member alone (ngcompiler `_createUpdates`).
          if (_isStaticQuery(r) == static && !(r.compat && r.query.meta.first && !participates(r.query)))
            r.statement,
      ];

  int get depth => parent == null ? 0 : parent!.depth + 1;

  /// AngularDart views: the component and `DirectiveRef` fields of this view
  /// in ngcompiler's destroy order (`_bindDestroyCallbacks`, bound after the
  /// children of each element: descendants first), and the component fields
  /// (whose views ngcompiler destroys before any `ngOnDestroy`).
  final List<String> _compatDestroyOrder = [];
  final List<String> _compatDestroyedViews = [];

  /// Records the destruction of [host]'s component and directives, after
  /// its children (AngularDart views only).
  /// Number of components and directives of this view that may have content,
  /// view or destroy hooks, created so far.
  int _postOrderHooksCount = 0;

  static bool _hasPostOrderHooks(DirectiveMeta m) =>
      m.lifecycle.any((i) => i.startsWith('AfterContent') || i.startsWith('AfterView') || i == 'OnDestroy') ||
      m.classInfo.superclass != null ||
      m.classInfo.mixins.isNotEmpty;

  /// Ends an element: the content, view and destroy hooks of its directives run after
  /// those of its content (Angular's `registerPostOrderHooks`). They are
  /// registered when the directives are created, which is the right order
  /// unless its content registered some too ([countBefore] is
  /// [_postOrderHooksCount] before the content).
  void _postOrderHooks(_Host host, int countBefore) {
    if (_postOrderHooksCount == countBefore) return;
    void directive(ScopeEntry<DirectiveMeta> d) {
      final ref = host.directiveFields[d]?.$2;
      if (ref != null && _hasPostOrderHooks(d.meta)) create.line('moveHooksToEnd($ref);');
    }

    host.componentHostDirectives.forEach(directive);
    host.directives.take(host.beforeComponent).forEach(directive);
    final component = host.component;
    if (component != null && _hasPostOrderHooks(component.meta)) {
      create.line('moveHooksToEnd(${host.componentField});');
    }
    host.directives.skip(host.beforeComponent).forEach(directive);
  }

  void _recordCompatDestroy(_Host host) {
    if (!comp.meta.isCompat) return;
    void directive(ScopeEntry<DirectiveMeta> d) {
      final ref = host.directiveFields[d]?.$2;
      if (ref != null) _compatDestroyOrder.add(ref);
    }

    host.directives.take(host.beforeComponent).forEach(directive);
    final cf = host.componentField;
    if (cf != null) {
      _compatDestroyedViews.add(cf);
      _compatDestroyOrder.add(cf);
    }
    host.directives.skip(host.beforeComponent).forEach(directive);
  }

  int _n = 0;
  String next(String prefix) => '$prefix${_n++}';

  /// Code reaching the component view from this view.
  String get componentPath {
    var path = 'this';
    var v = this;
    while (v.parent != null) {
      path = path == 'this' ? 'declaration' : '$path.declaration';
      v = v.parent!;
    }
    return path;
  }

  /// Resolves a template name visible from this view.
  String? resolve(String name) => lookup(name)?.code;

  /// The local [name] visible from this view: its declaration, the view
  /// declaring it and the code reading it from this view. Records the use
  /// (see [_Component.recordLocals]).
  ({_Local local, _View owner, String code})? lookup(String name) {
    var prefix = '';
    _View? v = this;
    while (v != null) {
      final local = v.locals[name];
      if (local != null) {
        final uses = comp._localUses;
        if (uses.isNotEmpty) uses.last.add(local);
        return (local: local, owner: v, code: local.at(prefix));
      }
      prefix = '${prefix}declaration.';
      v = v.parent;
    }
    return null;
  }

  String get baseClass {
    final p = parent?.typeName;
    switch (kind) {
      case _ViewKind.component:
        return 'ngx.ComponentView<${comp.className}>';
      case _ViewKind.embedded:
        return 'ngx.EmbeddedView<$p>';
      case _ViewKind.forItem:
        return 'ngx.ForView<$p, Object?>';
      case _ViewKind.template:
        return 'ngx.TemplateView<$p, Object?>';
      case _ViewKind.boundaryError:
        return 'ngx.BoundaryErrorView<$p>';
    }
  }

  String get constructor {
    switch (kind) {
      case _ViewKind.component:
        return '$className(super.ref);';
      case _ViewKind.embedded:
        return '$className(super.declaration);';
      case _ViewKind.forItem:
        return '$className(super.declaration, super.\$implicit, super.index, super.count);';
      case _ViewKind.template:
      case _ViewKind.boundaryError:
        return '$className(super.declaration, super.context);';
    }
  }

  // ---------------------------------------------------------------------------

  /// Generates the nodes of this view.
  void build(List<t.Node> nodes, _Parent parent) {
    _hoistReferences(nodes);
    _hoistLets(nodes);
    _nodes(nodes, parent, 'injector');
  }

  /// Template references are visible in the whole view (and child views),
  /// even before their declaration (Angular's reference hoisting).
  final Map<t.Reference, String> _refFields = {};

  /// Elements of this view referenced by `@defer` DOM triggers, by
  /// reference name (Angular's per-view trigger target scope).
  final Map<String, t.Element> _triggerTargets = {};

  /// Fields keeping the native node of trigger target elements.
  final Map<t.Element, String> _triggerFields = {};

  void _emitTriggerField(t.Element n, String native) {
    final field = _triggerFields[n];
    if (field == null) return;
    fields.add('late final Object $field;');
    create.line('$field = $native;');
  }

  /// `@let` declarations are visible in the whole view: the child views and
  /// the listeners preceding them may read them. Their fields are `late`.
  void _hoistLets(List<t.Node> nodes) {
    for (final n in nodes) {
      if (n is t.Element) {
        _hoistLets(n.children);
      } else if (n is t.LetDeclaration) {
        if (locals.containsKey(n.name)) {
          comp.errorAt(n.sourceSpan,
              'Cannot declare @let called \'${n.name}\' as there is another symbol in the template with the same name.',
              code: 'NG8017');
        }
        locals[n.name] = _lets[n] = _Local('v\$${n.name}', let: n, source: (ast: n.value, view: this, isItem: false));
      }
    }
  }

  final Map<t.LetDeclaration, _Local> _lets = Map.identity();

  /// The names of the references and `@let`s declared in a view of [nodes].
  static Iterable<String> _declaredNames(List<t.Node> nodes) sync* {
    for (final n in nodes) {
      switch (n) {
        case t.Element():
          yield* n.references.map((r) => r.name);
          yield* _declaredNames(n.children);
        case t.Template():
          yield* n.references.map((r) => r.name);
        case t.LetDeclaration():
          yield n.name;
      }
    }
  }

  void _hoistReferences(List<t.Node> nodes) {
    for (final n in nodes) {
      List<t.Reference>? refs;
      List<t.Node> children = const [];
      if (n is t.Element) {
        refs = n.references;
        children = n.children;
        for (final r in n.references) {
          if (comp.deferTriggerReferences.contains(r.name) && !_triggerTargets.containsKey(r.name)) {
            _triggerTargets[r.name] = n;
            _triggerFields[n] ??= next('_te');
          }
        }
      } else if (n is t.Template) {
        refs = n.references;
        // Inline templates (`<div *dir #ref>`) put the reference on the
        // element inside, which belongs to the template's view.
      } else if (n is t.Content) {
        refs = n.references;
      }
      if (refs != null) {
        for (final r in refs) {
          final field = next('_r');
          _refFields[r] = field;
          if (locals.containsKey(r.name)) {
            if (comp.meta.isCompat) {
              // ngcompiler (template_parser.dart `_assertNoReferenceDuplicationOnTemplate`,
              // from Angular 2's) only warns; the last reference wins.
              comp.diagnostic(
                  r.sourceSpan.start.offset, r.sourceSpan.end.offset, 'Reference "#${r.name}" is defined several times',
                  isError: false, code: 'NG8017');
            } else {
              // The first one is read by expressions; queries match them all.
              continue;
            }
          }
          locals[r.name] = _Local(field, isReference: true);
        }
      }
      _hoistReferences(children);
    }
  }

  void _nodes(List<t.Node> nodes, _Parent parent, String inj) {
    for (final n in nodes) {
      _node(n, parent, inj);
    }
  }

  void _node(t.Node n, _Parent parent, String inj) {
    if (n is t.Element) {
      final (ns, local) = splitNsName(n.name);
      if (ns == null && local == 'ng-container') {
        _elementContainer(n, parent, inj);
      } else {
        _element(n, ns, local, parent, inj);
      }
    } else if (n is t.Text) {
      // Text of an i18n block is part of its message.
      if (parent is _I18nParent) return;
      _createNode(parent, 'appendText', dartString(n.value));
    } else if (n is t.BoundText) {
      if (parent is _I18nParent) {
        _i18nBoundText(n, parent, inj);
      } else {
        _boundText(n, parent, inj);
      }
    } else if (n is t.Template) {
      _template(n, parent, inj);
    } else if (n is t.Content) {
      _content(n, parent, inj);
    } else if (n is t.IfBlock) {
      _ifBlock(n, parent, inj);
    } else if (n is t.SwitchBlock) {
      _switchBlock(n, parent, inj);
    } else if (n is t.ForLoopBlock) {
      _forBlock(n, parent, inj);
    } else if (n is t.LetDeclaration) {
      _let(n, inj);
    } else if (n is t.DeferredBlock) {
      _deferBlock(n, parent, inj);
    } else if (n is t.Icu) {
      _i18nIcu(n, parent, inj);
    } else if (n is t.BoundaryBlock) {
      _boundaryBlock(n, parent, inj);
    } else if (n is t.ContentBlock) {
      _contentBlock(n);
    } else if (n is t.Comment || n is t.UnknownBlock) {
      // Comments are dropped; unknown blocks were reported by the parser.
    }
  }

  // ----- expressions ---------------------------------------------------------

  _Scope scope(String inj, {String? eventVar, String? eventClass}) => _Scope(this, inj, eventVar, eventClass);

  String value(e.AST ast, String inj, {bool mapContext = false}) =>
      ExpressionTranslator(scope(inj), mapContext: mapContext).value(ast);

  String condition(e.AST ast, String inj) => ExpressionTranslator(scope(inj)).condition(ast);

  /// Emits a change-detected binding into updateView.
  /// Emits the check of [valueCode] and the code that applies a new value.
  /// [name] identifies the binding in NG0100 (Angular's
  /// `storePropertyBindingMetadata`). [type] is the type the value is
  /// created for, when its own expression does not tell it.
  void binding(String valueCode, void Function(String v, String prev) apply, [String? name, String? type]) {
    final b = next('_b');
    // AngularDart: the previous value is null at first, so a binding that
    // starts as null writes nothing (an input keeps its initializer).
    fields.add(comp.meta.isCompat ? 'Object? $b;' : 'Object? $b = ngx.unset;');
    final v = next('v');
    update.line('final ${type == null ? '' : '$type '}$v = $valueCode;');
    final check = comp.meta.isCompat ? 'ngxc' : 'ngx';
    final label = name == null || comp.meta.isCompat ? '' : ', ${dartString(name)}';
    update.block('if ($check.bindingUpdated($b, $v$label))', () {
      apply(v, b);
      update.line('$b = $v;');
    });
  }

  // ----- text ----------------------------------------------------------------

  void _boundText(t.BoundText n, _Parent parent, String inj) {
    final tf = next('_t');
    fields.add('late final Object $tf;');
    _createNode(parent, 'appendText', "''", assign: tf);
    var ast = n.value;
    if (ast is e.ASTWithSource) ast = ast.ast;
    final code = ast is e.Interpolation
        ? ExpressionTranslator(scope(inj)).interpolation(ast)
        : 'ngx.str(${value(n.value, inj)})';
    binding(code, (v, _) => update.line('r.setValue($tf, $v);'));
  }

  // ----- elements ------------------------------------------------------------

  static bool _isI18nAttr(String name) => name == 'i18n' || name.startsWith('i18n-');

  /// `animate.enter="..."` / `animate.leave="..."`: animation instructions,
  /// not attributes (Angular's `binding_specialization` phase).
  static bool _isAnimateAttr(String name) => name.startsWith('animate.');

  /// The static attributes of an element as a const list of name/value
  /// pairs (`''` when there are none, Angular's `consts` entry of the
  /// element), or null when one is namespaced or translated.
  String? _constStaticAttributes(List<t.TextAttribute> attributes) {
    final pairs = <String>[];
    for (final a in attributes) {
      if (_isI18nAttr(a.name) || comp.meta.isCompat && a.name == 'ngProjectAs' || _isAnimateAttr(a.name)) continue;
      if (a.name.startsWith(':') || a.i18n is i18n.Message) return null;
      pairs
        ..add(dartString(a.name))
        ..add(dartString(a.value));
    }
    return pairs.isEmpty ? '' : 'const [${pairs.join(', ')}]';
  }

  /// Writes again the static attributes of an element that a directive
  /// writes too: the template wins over the `host` of the directives
  /// (Angular's `mergeHostAttrs`), which are created after the element.
  void _restoreStaticAttributes(String el, List<t.TextAttribute> attributes, _Host host) {
    if (attributes.isEmpty || comp.meta.isCompat) return;
    final written = {for (final d in host.all) ...d.meta.host.attributes.keys}..remove('class');
    if (host.styling != null) written.remove('style');
    if (written.isEmpty) return;
    for (final a in attributes) {
      if (!written.contains(a.name) || _isAnimateAttr(a.name)) continue;
      if (a.name == 'style') {
        create.line('ngx.parseStyle(${_i18nAttrValue(a)}).forEach((k, v) => ngx.setStyleProperty(r, $el, k, v));');
      } else {
        create.line('r.setAttribute($el, ${dartString(a.name)}, ${_i18nAttrValue(a)});');
      }
    }
  }

  void _staticAttributes(String el, List<t.TextAttribute> attributes) {
    for (final a in attributes) {
      if (_isI18nAttr(a.name) || comp.meta.isCompat && a.name == 'ngProjectAs' || _isAnimateAttr(a.name)) continue;
      if (a.name.startsWith(':')) {
        final (ns, local) = splitNsName(a.name, false);
        create.line('r.setAttribute($el, ${dartString(local)}, ${_i18nAttrValue(a)}'
            '${ns == null ? '' : ', ${dartString(ns)}'});');
      } else {
        create.line('r.setAttribute($el, ${dartString(a.name)}, ${_i18nAttrValue(a)});');
      }
    }
  }

  void _element(t.Element n, String? ns, String local, _Parent parent, String inj) {
    final matched = comp.match(n);
    final components = [
      for (final m in matched)
        if (m.meta.isComponent) m
    ];
    if (components.length > 1) {
      final (:start, :end) = tagNameSpan(n);
      comp.diagnostic(start, end,
          "Multiple components match node with tagname ${n.name}: ${components.map((c) => "'${c.meta.name}'").join(', ')}.",
          code: 'NG8023');
    }
    final component = components.isEmpty ? null : components.first;
    final selected = [
      for (final m in matched)
        if (!m.meta.isComponent) m
    ];
    final (componentHostDirectives, hostDirectives) = comp.hostDirectivesOf(n, component, selected);
    final directives = [...hostDirectives, ...selected];
    // Like Angular's TcbDomSchemaCheckerOp, the element itself is checked
    // only when no directive matches it (`<router-outlet>` is a directive).
    if (matched.isEmpty && !comp.gen._registry.hasElement(n.name, comp.meta.schemas)) {
      comp.errorAt(
          n.startSourceSpan,
          "'${n.name}' is not a known element:\n"
          "1. If '${n.name}' is an Angular component, then verify that it is included in the "
          "'@Component.imports' of this component.\n"
          "${n.name.contains('-') ? "2. If '${n.name}' is a Web Component then add 'customElementsSchema' to the "
              "'@Component.schemas' of this component to suppress this message." : "2. To allow any element add "
              "'noErrorsSchema' to the '@Component.schemas' of this component."}",
          code: 'NG8001');
    }

    final el = next('e');
    final attrs = ns == null ? _constStaticAttributes(n.attributes) : null;
    final _I18nTag? i18nTag;
    if (attrs != null) {
      // Created, given its static attributes and attached by one instruction.
      i18nTag = _i18nOpenTag(parent, n, n.i18n);
      _createNode(i18nTag == null ? parent : null, attrs.isEmpty ? 'appendElement' : 'appendElementWithAttributes',
          [dartString(local), if (attrs.isNotEmpty) attrs].join(', '),
          assign: 'final $el');
      _emitTriggerField(n, el);
    } else {
      create.line('final $el = nr.createElement(${dartString(local)}${ns == null ? '' : ', ${dartString(ns)}'});');
      _emitTriggerField(n, el);
      _staticAttributes(el, n.attributes);
      i18nTag = _i18nOpenTag(parent, n, n.i18n);
      if (i18nTag == null) {
        final a = parent.append(el);
        if (a.isNotEmpty) create.line(a);
      }
    }
    if (comp.gen.extendedDiagnostics.enableTemplateSourceLocations) _attachSourceLocation(n, el);
    if (i18nTag != null && component == null) {
      create.line('${i18nTag.block.field}.element(${i18nTag.index}, $el);');
    }

    final host = _instantiate(
      node: n,
      native: el,
      component: component,
      directives: directives,
      componentHostDirectives: componentHostDirectives,
      inj: inj,
      staticAttrs: n.attributes,
      bindingNames: _bindingNames(n.inputs, n.attributes),
      inputs: n.inputs,
    );
    _restoreStaticAttributes(el, n.attributes, host);
    _references(n.references, host, elementNative: el, tagName: local, namespace: ns);
    comp.checkHost(n, host);
    _staticInputs(n.attributes, host);
    _animations(n, el, host, inj);
    final controlUpdate = _controlCreate(n, host, el);
    _inputs(n, n.inputs, host, el, tagName: n.name, attributes: n.attributes);
    if (controlUpdate != null) update.line(controlUpdate);
    _outputs(n, n.outputs, host, el, inj, isElement: true);
    _preOrderHooks(host);
    final hostQueries = _enterQueryNode(n, host, native: el, inj: inj, transparent: false);

    // Children.
    final hooksCount = _postOrderHooksCount;
    final childInj = host.injector ?? inj;
    final i18nRoot = _i18nStartRoot(n.i18n);
    final i18nParent = i18nTag?.childParent ?? (i18nRoot == null ? null : _I18nParent(i18nRoot, -1));
    if (component != null) {
      final route = _projectContent(n.children, component, host, el, childInj, i18n: i18nParent);
      if (i18nTag != null) create.line('${i18nTag.block.field}.component(${i18nTag.index}, $el, $route);');
      if (i18nRoot != null) _i18nEndBlock(i18nRoot, 'ngx.I18nTarget.route($route)');
    } else {
      _nodes(n.children, i18nParent ?? _ElementParent(el), childInj);
      if (i18nRoot != null) _i18nEndBlock(i18nRoot, 'ngx.I18nTarget.element($el)');
    }
    _i18nCloseTag(i18nTag);
    _postOrderHooks(host, hooksCount);
    _leaveQueryNode(hostQueries);
    _recordCompatDestroy(host);
  }

  /// Port of the `attachSourceLocations` phase and of its instruction: the
  /// attribute does not take part in the matching of directives, nor does it
  /// replace one of the template.
  void _attachSourceLocation(t.Element n, String el) {
    const name = 'data-ng-source-location';
    final info = comp.info;
    if (info == null || n.attributes.any((a) => a.name == name)) return;
    final start = n.startSourceSpan.start.offset;
    final location = info.spanTarget(comp.meta, start, start);
    final path = comp.gen.program.packages.packageRelativePath(Uri.file(location.path));
    if (path == null) return;
    final lineStart = location.start == 0 ? 0 : location.text.lastIndexOf('\n', location.start - 1) + 1;
    final line = '\n'.allMatches(location.text.substring(0, lineStart)).length;
    create.line('r.setAttribute($el, ${dartString(name)}, '
        "${dartString('$path@o:${location.start},l:$line,c:${location.start - lineStart}')});");
  }

  void _elementContainer(t.Element n, _Parent parent, String inj) {
    final matched = comp.match(n);
    for (final m in matched) {
      if (m.meta.isComponent) {
        comp.errorAt(n.startSourceSpan, 'Components cannot be used on <ng-container>', code: 'NG0300');
      }
    }
    final selected = [
      for (final m in matched)
        if (!m.meta.isComponent) m
    ];
    final directives = [...comp.hostDirectivesOf(n, null, selected).$2, ...selected];
    final anchor = next('a');
    create.line("final $anchor = nr.createComment('');");
    _emitTriggerField(n, anchor);
    final host = _instantiate(
      node: n,
      native: anchor,
      component: null,
      directives: directives,
      inj: inj,
      staticAttrs: n.attributes,
      anchorContainer: true,
      bindingNames: _bindingNames(n.inputs, n.attributes),
    );
    _references(n.references, host, elementNative: null, containerAnchor: anchor);
    comp.checkHost(n, host);
    _staticInputs(n.attributes, host);
    _animations(n, anchor, host, inj);
    _inputs(n, n.inputs, host, anchor, tagName: 'ng-container', attributes: n.attributes);
    _outputs(n, n.outputs, host, anchor, inj);
    _preOrderHooks(host);
    final hostQueries = _enterQueryNode(n, host, native: anchor, inj: inj, transparent: true);
    final i18nTag = _i18nOpenTag(parent, n, n.i18n);
    final i18nRoot = _i18nStartRoot(n.i18n);
    final childParent = i18nTag?.childParent ?? (i18nRoot == null ? parent : _I18nParent(i18nRoot, -1));
    final hooksCount = _postOrderHooksCount;
    if (childParent is _ProjectedContainerParent) {
      for (final child in n.children) {
        _node(child, childParent.parentFor(child), host.injector ?? inj);
      }
    } else {
      _nodes(n.children, childParent, host.injector ?? inj);
    }
    _postOrderHooks(host, hooksCount);
    if (i18nRoot != null) _i18nEndBlock(i18nRoot, _i18nTargetOf(parent));
    _leaveQueryNode(hostQueries);
    _recordCompatDestroy(host);
    // The anchor follows the container's children (Ivy's end anchor).
    if (i18nTag != null) {
      create.line('${i18nTag.block.field}.container(${i18nTag.index}, $anchor);');
      _i18nCloseTag(i18nTag);
    } else {
      final a = parent.append(anchor);
      if (a.isNotEmpty) create.line(a);
    }
  }

  /// Names of the inputs and attributes of a node that can bind directive
  /// inputs.
  static Set<String> _bindingNames(List<t.BoundAttribute> inputs, List<t.TextAttribute> attributes) => {
        for (final b in inputs)
          if (b.type == e.BindingType.Property || b.type == e.BindingType.TwoWay) b.name,
        for (final a in attributes) a.name,
      };

  /// `animate.enter` / `animate.leave` on an element: static classes,
  /// bound values (evaluated when the animation runs) and listeners, in the
  /// creation pass right after the element (Angular's `convertAnimations`
  /// phase).
  void _animations(t.Element n, String native, _Host host, String inj) {
    String? kindOf(String name, ParseSourceSpan span) {
      if (name == 'animate.enter') return 'Enter';
      if (name == 'animate.leave') return 'Leave';
      comp.errorAt(span, "Can't bind to '$name': only 'animate.enter' and 'animate.leave' are supported.",
          code: 'NG8002');
      return null;
    }

    final valueInj = host.injector ?? 'injector';
    for (final a in n.attributes) {
      if (!_isAnimateAttr(a.name)) continue;
      final kind = kindOf(a.name, a.sourceSpan);
      if (kind == null) continue;
      create.line('ngx.animate$kind(this, $native, ${dartString(a.value)});');
    }
    for (final b in n.inputs) {
      if (b.type != e.BindingType.Animation) continue;
      final kind = kindOf(b.name, b.sourceSpan);
      if (kind == null) continue;
      final code = value(b.value, valueInj);
      create.line('ngx.animate$kind(this, $native, () => $code);');
    }
    for (final ev in n.outputs) {
      if (ev.type != e.ParsedEventType.Animation) continue;
      final kind = kindOf(ev.name, ev.sourceSpan);
      if (kind == null) continue;
      final body = _handlerBody(ev, host.injector ?? inj, isDom: false);
      create
          .line('ngx.animate${kind}Listener(this, $native, (\$event) {$body});');
    }
  }

  /// The classes of the AngularDart directives of [dirs] injectable only
  /// locally (`Visibility.local`, their default), as a constant set, or
  /// null (see `NodeInjector.localDirectiveTokens`).
  String? _localDirectiveTokens(List<ScopeEntry<DirectiveMeta>?> dirs) {
    final local = [
      for (final d in dirs)
        if (d != null && d.meta.isCompat && !d.meta.visibilityAll) d.classRef,
    ];
    return local.isEmpty ? null : 'const <Object>{${local.join(', ')}}';
  }

  static Iterable<String> _referenceNames(t.Node node) => switch (node) {
        t.Element(:final references) || t.Template(:final references) => references.map((r) => r.name),
        _ => const [],
      };

  /// Instantiates the component and directives of a node.
  _Host _instantiate({
    required t.Node node,
    required String native,
    required ScopeEntry<DirectiveMeta>? component,
    required List<ScopeEntry<DirectiveMeta>> directives,
    List<ScopeEntry<DirectiveMeta>> componentHostDirectives = const [],
    required String inj,
    required List<t.TextAttribute> staticAttrs,
    bool anchorContainer = false,
    bool embeddedTemplate = false,
    void Function(String? injector)? beforeDirectives,
    Set<String> bindingNames = const {},
    List<t.BoundAttribute> inputs = const [],
  }) {
    final host = _Host(component, directives, componentHostDirectives, comp.directivesBefore(component, directives));
    if (!anchorContainer) _elementStyling(host, native, staticAttrs, inputs);
    if (component == null && directives.isEmpty) {
      beforeDirectives?.call(null);
      return host;
    }
    // Generic directives binding an input whose type mentions their type
    // parameters get their type arguments inferred (Angular's
    // `TcbDirectiveCtorOp`); the others are instantiated to bounds. The
    // arguments of AngularDart's `directiveTypes:` come first.
    for (final d in host.all) {
      final explicit = !d.meta.hasTypeCtor ? null : comp.meta.explicitTypeArguments(d.meta, _referenceNames(node));
      if (explicit == null && !d.meta.infersTypeArgumentsFrom(bindingNames)) continue;
      final site = _TypeCtorSite(this, d, next('_tc'), typeArguments: explicit);
      host.typeCtorSites[d] = site;
      comp.typeCtorSites.add(site);
    }
    final attrsCode = _i18nAttrMapCode(staticAttrs);
    // Providers of the element, resolved once per element site (Angular
    // resolves them in the first create pass): a lazily initialized static
    // of the view class. A component host without directive providers uses
    // the table cached for the component definition.
    List<String> providersOf(List<ScopeEntry<DirectiveMeta>> list) => [
          for (final d in list)
            if (d.meta.providersSource != null) '${d.defRef}.providers!()',
        ];
    final directiveProviders = providersOf(directives);
    final hostDirectiveProviders = providersOf(componentHostDirectives);
    String? providers;
    if (directiveProviders.isNotEmpty || hostDirectiveProviders.isNotEmpty) {
      providers = next('_np');
      final componentArgs = component == null
          ? ''
          : 'viewProviders: ${component.defRef}.viewProviders?.call(), '
              '${hostDirectiveProviders.isEmpty ? '' : 'hostDirectiveProviders: [${hostDirectiveProviders.join(', ')}], '}'
              'componentProviders: ${component.defRef}.providers?.call(), ';
      extraMembers.add('static final ngx.NodeProviders $providers = '
          'ngx.NodeProviders.resolve(${componentArgs}directiveProviders: [${directiveProviders.join(', ')}]);');
    }
    if (component != null) {
      final cf = next('_cmp');
      final componentSite = host.typeCtorSites[component];
      fields.add('late final ngx.ComponentRef<${component.classType}> $cf;');
      // The host's directives are registered before the component is
      // created, which may inject them.
      final local = _localDirectiveTokens([component, ...directives]);
      final register = [
        if (local != null) 'i.localDirectiveTokens = $local;',
        for (final d in [...componentHostDirectives, ...directives])
          'i.registerDirectiveFactory(${d.classRef}, ${host.typeCtorSites[d]?.field ?? '${d.defRef}.factory'}, ${d.defRef});',
      ];
      String? hostInjector;
      final before = [...componentHostDirectives, ...directives.take(host.beforeComponent)];
      if (before.isNotEmpty) {
        // Created, with their host bindings, before the component.
        hostInjector = next('_i');
        fields.add('late final ngx.NodeInjector $hostInjector;');
        register.add('$hostInjector = i;');
        for (final d in before) {
          _createDirective(d, host, hostInjector, native, register.add);
        }
      }
      create.line('$cf = createChildComponent(${component.defRef}, $native, $inj'
          '${register.isEmpty ? '' : ', registerDirectives: (i) { ${register.join(' ')} }'}'
          '${attrsCode == null ? '' : ', attributes: $attrsCode'}'
          '${providers == null ? '' : ', nodeProviders: $providers'}'
          '${host.styling == null ? '' : ', styling: ${host.styling}'}'
          '${componentSite == null ? '' : ', factory: ${componentSite.field}.factory, '
              'template: ${componentSite.field}.template'});');
      if (_hasPostOrderHooks(component.meta)) _postOrderHooksCount++;
      host
        ..componentField = cf
        ..injector = hostInjector ?? '$cf.injector';
      if (componentSite != null) {
        final ci = next('_ci');
        fields.add('late final $ci = ngx.typedInstance($cf.instance, ${componentSite.field}.factory);');
        host.typedComponentField = ci;
      }
    } else {
      final i = next('_i');
      fields.add('late final ngx.NodeInjector $i;');
      create.line('$i = ngx.NodeInjector($inj, $native, renderer: r, view: this'
          '${providers == null ? '' : ', providers: $providers'})'
          '${attrsCode == null ? '' : '..attributes = $attrsCode'};');
      if (providers != null) {
        create.line(comp.meta.isCompat ? 'addCleanup($i.destroy);' : 'addProviderHooks($i);');
      }
      host.injector = i;
      if (anchorContainer && directives.isNotEmpty) {
        // ViewContainerRef on <ng-container>/<ng-template> uses its anchor.
        final vc = next('_vc');
        fields.add('late final ngx.ViewContainer $vc;');
        create.line('addContainer($vc = ngx.ViewContainer(this, $native));');
        create.line('$i.viewContainer = $vc;');
      }
    }
    final injector = host.injector!;
    beforeDirectives?.call(injector);
    // The only directive of an element: registered and created by one call.
    final single = component == null &&
        directives.length == 1 &&
        host.typeCtorSites[directives.single] == null &&
        _localDirectiveTokens(directives) == null;
    if (component == null && !single) {
      final local = _localDirectiveTokens(directives);
      if (local != null) create.line('$injector.localDirectiveTokens = $local;');
      for (final d in directives) {
        final factory = host.typeCtorSites[d]?.field ?? '${d.defRef}.factory';
        create.line('$injector.registerDirectiveFactory(${d.classRef}, $factory, ${d.defRef});');
      }
    }
    for (final d in directives.skip(host.beforeComponent)) {
      _createDirective(d, host, injector, native, create.line, single: single,
          embeddedTemplate: embeddedTemplate,
          containerTag: !anchorContainer ? null : (embeddedTemplate ? 'ng-template' : 'ng-container'));
    }
    return host;
  }

  /// Creates the `ElementStyling` of an element where several sources may
  /// bind the same class or style: the template ([inputs], [staticAttrs])
  /// and the host bindings of its directives. Other elements do without it.
  void _elementStyling(_Host host, String native, List<t.TextAttribute> staticAttrs, List<t.BoundAttribute> inputs) {
    if (comp.meta.isCompat) return;
    final sources = [
      for (final d in host.all)
        if (d.meta.host.properties.isNotEmpty || d.meta.host.attributes.isNotEmpty) _StylingSource.ofHost(d.meta.host),
    ];
    if (sources.isEmpty) return;
    bool consumed(String name) => host.all.any((d) => d.meta.inputByBinding(name) != null);
    String staticAttr(String name) => staticAttrs.where((a) => a.name == name).firstOrNull?.value ?? '';
    final classes = staticAttr('class'), styles = staticAttr('style');
    final template = _StylingSource(hasStaticClass: classes.isNotEmpty, hasStaticStyle: styles.isNotEmpty);
    for (final b in inputs) {
      switch (b.type) {
        case e.BindingType.Class:
          template.classes.add(b.name);
        case e.BindingType.Style:
          template.styles.add(b.name);
        case e.BindingType.Property when b.name == 'class' && !consumed('class'):
          template.classMap = true;
        case e.BindingType.Property when b.name == 'style' && !consumed('style'):
          template.styleMap = true;
        default:
      }
    }
    if (!_StylingSource.collide([template, ...sources])) return;
    final field = next('_st');
    fields.add('late final ngx.ElementStyling $field;');
    create.line('$field = ngx.ElementStyling(r, $native, ${dartString(classes)}, ${dartString(styles)});');
    host.styling = field;
  }

  /// Creates directive [d] of [host], registered in [injector].
  void _createDirective(
      ScopeEntry<DirectiveMeta> d, _Host host, String injector, String native, void Function(String line) emit,
      {bool single = false, bool embeddedTemplate = false, String? containerTag}) {
    final df = next('_d');
    final styling = host.styling == null ? '' : ', ${host.styling}';
    final site = host.typeCtorSites[d];
    if (single) {
      fields.add('late final ${d.classType} $df;');
      emit('$df = $injector.createDirective(${d.classRef}, ${d.defRef});');
    } else if (site == null) {
      fields.add('late final ${d.classType} $df;');
      emit('$df = $injector.directive<${d.classType}>(${d.classRef});');
    } else {
      // Typed by the type constructor's factory; created here, in
      // matching order.
      fields.add('late final $df = $injector.typedDirective(${d.classRef}, ${site.field});');
      emit('$df;');
    }
    String? refField;
    if (_hasPostOrderHooks(d.meta)) _postOrderHooksCount++;
    if (_needsDirectiveRef(d.meta)) {
      refField = next('_dr');
      fields.add('late final ngx.DirectiveRef<${d.classType}> $refField;');
      // AngularDart: the directives of a <template> have no host bindings
      // nor host listeners (ngcompiler binds neither on embedded
      // templates).
      if (embeddedTemplate && comp.meta.isCompat) {
        emit('addDirective($refField = ngx.DirectiveRef($df, $native, this));');
      } else if (host.componentHostDirectives.contains(d)) {
        emit('$refField = addHostDirectiveRef($df, $native, ${d.defRef}$styling);');
      } else if (containerTag != null && _mayBindHost(d.meta)) {
        emit('$refField = addContainerDirectiveRef($df, $native, ${d.defRef}, ${dartString(containerTag)});');
      } else {
        emit('$refField = addDirectiveRef($df, $native, ${d.defRef}$styling);');
      }
    }
    host.directiveFields[d] = (df, refField);
  }

  /// Whether [m] may write to its host element.
  static bool _mayBindHost(DirectiveMeta m) =>
      m.host.properties.isNotEmpty ||
      m.host.attributes.isNotEmpty ||
      m.classInfo.superclass != null ||
      m.classInfo.mixins.isNotEmpty;

  static bool _needsDirectiveRef(DirectiveMeta m) {
    final h = m.host;
    return m.lifecycle.isNotEmpty ||
        h.properties.isNotEmpty ||
        h.listeners.isNotEmpty ||
        h.attributes.isNotEmpty ||
        m.classInfo.superclass != null ||
        m.classInfo.mixins.isNotEmpty;
  }

  static bool _hasPreOrderHooks(DirectiveMeta m) =>
      m.lifecycle.contains('OnChanges') ||
      m.lifecycle.contains('AfterChanges') ||
      m.lifecycle.contains('AfterChangesHook') ||
      m.lifecycle.contains('OnInit') ||
      m.lifecycle.contains('DoCheck') ||
      m.classInfo.superclass != null ||
      m.classInfo.mixins.isNotEmpty;

  static bool _hasOnChanges(DirectiveMeta m) =>
      m.lifecycle.contains('OnChanges') ||
      m.lifecycle.contains('AfterChanges') ||
      m.lifecycle.contains('AfterChangesHook') ||
      m.classInfo.superclass != null ||
      m.classInfo.mixins.isNotEmpty;

  void _preOrderHooks(_Host host) {
    void directive(ScopeEntry<DirectiveMeta> d) {
      final ref = host.directiveFields[d]?.$2;
      if (ref != null && _hasPreOrderHooks(d.meta)) update.line('$ref.ngDoCheckHooks();');
    }

    host.componentHostDirectives.forEach(directive);
    host.directives.take(host.beforeComponent).forEach(directive);
    final c = host.component;
    if (c != null && _hasPreOrderHooks(c.meta)) update.line('${host.componentField}.ngDoCheckHooks();');
    host.directives.skip(host.beforeComponent).forEach(directive);
  }

  // ----- references ----------------------------------------------------------

  void _references(List<t.Reference> refs, _Host host,
      {required String? elementNative,
      String? templateRef,
      String? containerAnchor,
      String? tagName,
      String? namespace}) {
    for (final r in refs) {
      final field = _refFields[r]!;
      if (r.value.isEmpty) {
        if (templateRef != null) {
          // AngularDart has its own `TemplateRef`, an extension type over this
          // one.
          final compat = comp.meta.isCompat;
          fields.add('late final ${compat ? 'ngxc.TemplateRef' : 'ngx.TemplateRef<Object?>'} $field;');
          create.line('$field = ${compat ? 'ngxc.TemplateRef($templateRef)' : templateRef};');
        } else if (host.component != null) {
          final site = host.typeCtorSites[host.component!];
          if (site != null) {
            fields.add('late final $field = ${host.instanceOf(host.component!)};');
            _refLocal(r)?.site = site;
          } else {
            fields.add('late final ${host.component!.classType} $field;');
            create.line('$field = ${host.componentField}.instance;');
          }
        } else if (elementNative != null && comp.meta.isCompat && comp.usesPackageWeb) {
          // AngularDart with package:web (ngx_dart): the DOM element typed as
          // ngx_compiler types it (`identifierFromTagName`), as members of
          // JS interop types cannot be read dynamically.
          final type = 'ngxw.${webElementClass(tagName ?? '', namespace)}';
          comp.usesWebTypes = true;
          fields.add('late final $type $field;');
          create.line('$field = $elementNative as $type;');
        } else if (elementNative != null && comp.meta.isCompat) {
          // AngularDart with dart:html: the DOM element, `dynamic` (its
          // members are read dynamically).
          fields.add('late final dynamic $field;');
          create.line('$field = $elementNative;');
        } else if (elementNative != null) {
          fields.add('late final ngx.ElementHandle $field;');
          create.line('$field = r.elementHandle($elementNative);');
        } else {
          // `#ref` on <ng-container>: Angular gives the comment node.
          fields.add('late final Object $field;');
          create.line('$field = $containerAnchor;');
        }
        continue;
      }
      ScopeEntry<DirectiveMeta>? target;
      // The last one wins (Angular's `saveNameToExportMap`).
      for (final d in host.inApplicationOrder) {
        if (d.meta.exportAs.contains(r.value)) target = d;
      }
      if (target == null) {
        comp.errorAt(r.sourceSpan, 'No directive found with exportAs \'${r.value}\'.', code: 'NG8003');
        fields.add('late final Object? $field;');
        create.line('$field = null;');
        continue;
      }
      final site = host.typeCtorSites[target];
      if (site != null) {
        // Typed like the instance it refers to.
        fields.add('late final $field = ${host.instanceOf(target)};');
        _refLocal(r)?.site = site;
      } else {
        fields.add('late final ${target.classType} $field;');
        create.line('$field = ${host.instanceOf(target)};');
      }
    }
    final node = elementNative ?? containerAnchor;
    if (refs.isNotEmpty && node != null && !comp.meta.isCompat) {
      // For `DebugElement.references`. Release builds drop it.
      final entries = [for (final r in refs) '${dartString(r.name)}: ${_refFields[r]}'].join(', ');
      create.line('if (ngx.ngDevModeEnabled) ngx.debugRecordReferences(this, $node, () => {$entries});');
    }
  }

  /// The local declared by reference [r] (hoisted in this view).
  _Local? _refLocal(t.Reference r) => locals[r.name];

  // ----- control directives ------------------------------------------------

  /// Port of the template pipeline's `specializeControlProperties` phase and
  /// of `ɵɵcontrolCreate`'s first create pass (core/view/control.dart):
  /// when [n] binds one of these properties and a control directive matches
  /// it, creates its `ControlDirectiveHost` and calls `ngControlCreate`.
  /// Returns the update-pass statement calling `ngControlUpdate`, if any.
  String? _controlCreate(t.Element n, _Host host, String native) {
    var eligible = false;
    for (final b in n.inputs) {
      final kinds = _controlProperties[b.name];
      if (kinds != null &&
          kinds.contains(b.type == e.BindingType.TwoWay
              ? 'twoWay'
              : b.type == e.BindingType.Property
                  ? 'property'
                  : '')) {
        eligible = true;
      }
    }
    for (final a in n.attributes) {
      if (_controlProperties[a.name]?.contains('attribute') ?? false) eligible = true;
    }
    if (!eligible) return null;
    ScopeEntry<DirectiveMeta>? control;
    for (final d in host.all) {
      if (d.meta.isControlDirective) {
        control = d;
        break;
      }
    }
    if (control == null) return null;

    final args = <String>[];
    final component = host.component;
    final tag = dartString('<${n.name}>');
    args.add(component == null
        ? 'descriptor: $tag'
        : 'descriptor: ngx.ngDevModeEnabled ? ${dartString('Component ${component.meta.name}')} : $tag');

    // Pass-through: another directive of the element has the control
    // directive's pass-through input.
    final passThrough = control.meta.controlPassThroughInput;
    final hasPassThrough = passThrough != null &&
        host.all.where((d) => !d.isHostDirective && d.meta.inputByBinding(passThrough) != null).length > 1;
    if (hasPassThrough) {
      args.add('hasPassThrough: true');
    } else {
      // Custom control: the first directive with a `value` (else `checked`)
      // model, i.e. an input and a `<name>Change` output
      // (`initializeCustomControlStatus`), its own or one exposed by a
      // directive it hosts.
      ScopeEntry<DirectiveMeta>? custom;
      String? model;
      bool hasModel(ScopeEntry<DirectiveMeta> d, String name) =>
          d.meta.inputByBinding(name) != null && d.meta.outputByBinding('${name}Change') != null;
      final selected = [
        for (final d in host.all)
          if (!d.isHostDirective) d
      ];
      for (final d in selected) {
        for (final name in const ['value', 'checked']) {
          if (hasModel(d, name)) {
            custom = d;
            model = name;
            break;
          }
        }
        if (custom != null) break;
      }
      if (custom == null) {
        for (final name in const ['value', 'checked']) {
          for (final d in host.all.where((d) => d.isHostDirective && hasModel(d, name))) {
            custom = selected.where((s) => host.hostDirectivesOf(s).contains(d)).firstOrNull;
            model = name;
            if (custom != null) break;
          }
          if (custom != null) break;
        }
      }
      if (custom != null) {
        args.add('customControl: ${host.instanceOf(custom)}');
        // The control and the host directives exposing bindings on it
        // (`listenToDirectiveOutput`, `setDirectiveInput`).
        final group = [...host.hostDirectivesOf(custom), custom];
        final inputNames = {
          for (final d in group.reversed)
            for (final i in d.meta.inputs) i.bindingPropertyName
        };
        args.add('customControlInputs: const {${inputNames.map(dartString).join(', ')}}');
        String listen(String name, String handler) => [
              for (final d in group)
                if (d.meta.outputByBinding(name) case final o?) _controlListen(host.instanceOf(d), o, native, handler),
            ].join(' ');
        args.add('listenModel: (l) { ${listen('${model}Change', '(\$event) { l(\$event); }')} }');
        final outputNames = {
          for (final d in group.reversed)
            for (final o in d.meta.outputs) o.bindingPropertyName
        };
        final cases = [
          for (final name in outputNames) 'case ${dartString(name)}: ${listen(name, '(_) { l(); }')}',
        ];
        args.add('listenOutput: (name, l) { switch (name) { ${cases.join(' ')} } }');
        final writes = [
          for (final d in group)
            if (d.meta.inputByBinding(model!) case final i?) _controlWriteInput(host, d, i, 'v'),
        ];
        // Each write declares its own locals.
        args.add('setModel: (v) { ${writes.length == 1 ? writes.single : writes.map((w) => '{ $w }').join(' ')} }');
      }
    }

    // Inputs of the element's other directives, by public name.
    final byName = <String, List<(ScopeEntry<DirectiveMeta>, InputMeta)>>{};
    for (final d in host.all) {
      if (identical(d, control)) continue;
      for (final i in d.meta.inputs) {
        (byName[i.bindingPropertyName] ??= []).add((d, i));
      }
    }
    if (byName.isNotEmpty) {
      final b = StringBuffer('setInputs: (name, v, p) { switch (name) {');
      byName.forEach((name, targets) {
        b.write(' case ${dartString(name)}: var set = false;');
        for (final (d, input) in targets) {
          final inst = host.instanceOf(d);
          b.write(' if (p == null || p(${_controlReadInput(inst, d.meta, input)}, $inst)) '
              '{ ${_controlWriteInput(host, d, input, 'v')} set = true; }');
        }
        b.write(' return set;');
      });
      b.write(' } return false; }');
      args.add(b.toString());
    }

    final ch = next('_ch');
    fields.add('late final ngx.ElementControlHost $ch;');
    create.line('$ch = ngx.ElementControlHost(this, $native, ${args.join(', ')});');
    final inst = host.instanceOf(control);
    create.line('$inst.ngControlCreate($ch);');
    if (!control.meta.hasControlUpdate) return null;
    return 'if (ngx.controlUpdatesEnabled) $inst.ngControlUpdate($ch);';
  }

  /// The properties whose bindings make an element a control directive host,
  /// with the binding kinds that count (`ELIGIBLE_CONTROL_PROPERTIES`).
  static const Map<String, Set<String>> _controlProperties = {
    'formField': {'property'},
    'formControl': {'property'},
    'formControlName': {'property', 'attribute'},
    'ngModel': {'attribute', 'property', 'twoWay'},
  };

  /// Subscribes [handler] to output [o] of [instance] for the lifetime of
  /// the view (Angular's `listenToDirectiveOutput` + `wrapListener`).
  String _controlListen(String instance, OutputMeta o, String native, String handler) {
    final source = '$instance.${o.classPropertyName}';
    final listener = 'outputListener($native, ${dartString(o.bindingPropertyName)}, $handler)';
    if (o.kind == OutputKind.stream) {
      final sub = next('sub');
      return 'final $sub = $source.listen($listener); addCleanup(() { $sub.cancel(); });';
    }
    if (o.kind == OutputKind.unknown) {
      return '$source.ngxOutput.listen(this, $native, ${dartString(o.bindingPropertyName)}, $handler);';
    }
    return 'addCleanup($source.subscribe($listener).unsubscribe);';
  }

  /// The current value of [input] of [instance] (Angular's
  /// `readInputFromDirective`): an unset required signal input reads null.
  static String _controlReadInput(String instance, DirectiveMeta meta, InputMeta input) {
    final prop = input.classPropertyName;
    if (input.isSignal) return '$instance.$prop.rawValue';
    if (!meta.isReadable(input)) return 'null';
    return '$instance.$prop';
  }

  /// Writes [v] (an `Object?`) to [input] of directive [d] untracked, with
  /// the `ngOnChanges` record and the OnPush dirty mark of a template binding
  /// (Angular's `writeToDirectiveInput` / `setDirectiveInput`).
  String _controlWriteInput(_Host host, ScopeEntry<DirectiveMeta> d, InputMeta input, String v) {
    final inst = host.instanceOf(d);
    final b = StringBuffer('final c = ngx.setActiveConsumer(null); try {');
    final rec = _recordChange(host, d, input, _controlReadInput(inst, d.meta, input),
        _transformed(d, input, input.hasDecoratorTransform ? 'ngx.typedValue($v)' : v));
    if (rec != null) b.write(' $rec');
    b.write(' ${_assignInput(inst, input, _transformed(d, input, 'ngx.typedValue($v)'))}');
    if (identical(d, host.component)) b.write(' ${host.componentField}.markInputChanged();');
    b.write(' } finally { ngx.setActiveConsumer(c); }');
    return b.toString();
  }

  // ----- inputs --------------------------------------------------------------

  /// Static attributes initialize directive inputs at creation (Angular's
  /// `setInputsFromAttrs`).
  ///
  /// AngularDart writes them in the first change detection, with the bound
  /// inputs: see [_inputs].
  void _staticInputs(List<t.Node> attributes, _Host host) {
    if (comp.meta.isCompat) return;
    for (final a in attributes) {
      if (a is! t.TextAttribute || _isI18nAttr(a.name)) continue;
      for (final d in host.all) {
        final input = d.meta.inputByBinding(a.name);
        if (input == null) continue;
        final target = host.instanceOf(d);
        var v = _staticInputValue(a, d, input);
        // Angular's `checkTypeOfAttributes`: a text attribute binds a string.
        host.typeCtorSites[d]?.bind(input, v, const {});
        v = _transformed(d, input, v);
        create.line(comp.spannedAt(_assignInput(target, input, v), a.sourceSpan));
        final rec = _recordChange(host, d, input, 'null', v);
        if (rec != null) create.line(rec);
      }
    }
  }

  /// The value the attribute [a] gives to [input].
  String _staticInputValue(t.TextAttribute a, ScopeEntry<DirectiveMeta> d, InputMeta input) {
    // AngularDart: an empty attribute sets a `bool` input to true
    // (`<my-button disabled>`, ngcompiler `bound_value_converter.dart`).
    final type = input.type?.replaceAll(' ', '');
    return d.meta.isCompat && a.value.isEmpty && (type == 'bool' || type == 'bool?') ? 'true' : _i18nAttrValue(a);
  }

  /// [v] through the `transform:` of the annotation of [input], if any.
  static String _transformed(ScopeEntry<DirectiveMeta> d, InputMeta input, String v) =>
      input.hasDecoratorTransform ? '${d.transformRef(input)}($v)' : v;

  String _assignInput(String target, InputMeta input, String v) => input.isSignal
      ? '$target.${input.classPropertyName}.applyValue($v);'
      : '$target.${input.classPropertyName} = $v;';

  String? _recordChange(_Host host, ScopeEntry<DirectiveMeta> d, InputMeta input, String prev, String v) {
    if (!_hasOnChanges(d.meta)) return null;
    // SimpleChanges are keyed by the declared (class property) name, not the
    // public alias (Angular's `NgOnChangesFeature`: `declaredInputs`).
    final name = dartString(input.classPropertyName);
    if (identical(d, host.component)) return '${host.componentField}.recordChange($name, $prev, $v);';
    final ref = host.directiveFields[d]?.$2;
    return ref == null ? null : '$ref.recordChange($name, $prev, $v);';
  }

  void _inputs(t.Node node, List<t.BoundAttribute> inputs, _Host host, String native,
      {required String tagName, required List<t.Node> attributes}) {
    String? elField;
    String element() {
      if (elField == null) {
        elField = next('_e');
        fields.add('late final Object $elField;');
        create.line('$elField = $native;');
      }
      return elField!;
    }

    // Styling contexts when `[class]` / `[style]` map bindings are present.
    String? classStyling;
    String? styleStyling;
    final staticAttrs = node is t.Element ? node.attributes : const <t.TextAttribute>[];
    String staticAttr(String name) {
      for (final a in staticAttrs) {
        if (a.name == name) return a.value;
      }
      return '';
    }

    bool consumed(t.BoundAttribute b) => host.all.any((d) => d.meta.inputByBinding(b.name) != null);
    // The renderer of the class and style bindings.
    final styler = host.styling == null ? 'r' : '${host.styling}.template';
    for (final b in inputs) {
      if (b.type != e.BindingType.Property || consumed(b) || _isContainer(node, tagName)) continue;
      if (b.name == 'class' && classStyling == null && !comp.meta.isCompat) {
        classStyling = next('_cls');
        fields.add('late final ngx.ClassStyling $classStyling;');
        create.line('$classStyling = ngx.ClassStyling($styler, $native, ${dartString(staticAttr('class'))});');
      } else if (b.name == 'style' && styleStyling == null) {
        styleStyling = next('_sty');
        fields.add('late final ngx.StyleStyling $styleStyling;');
        create.line('$styleStyling = ngx.StyleStyling($styler, $native, ${dartString(staticAttr('style'))});');
      }
    }

    // The type of the input of [d] the literal or function bound by [b] is
    // created for, or null for other expressions and unknown types.
    SourceType? contextType(t.BoundAttribute b, ScopeEntry<DirectiveMeta> d) {
      final ast = _unwrap(b.value);
      if (comp.meta.isCompat || ast is! e.LiteralArray && ast is! e.LiteralMap && ast is! e.ArrowFunction) return null;
      final input = d.meta.inputByBinding(b.name)!;
      if (input.transformParameter case final type?) {
        return _topType.hasMatch(type.text) || _privateName.hasMatch(type.text) ? null : type;
      }
      final type = d.meta.inputWriteType(input);
      if (type == null || _topType.hasMatch(type) || _privateName.hasMatch(type)) return null;
      final parameters = {
        ...?parseTypeParameters(d.meta.classInfo.typeParameters)?.map((p) => p.name),
        ...?input.typeScope?.parameters,
      };
      if (mentionsTypeParameter(type, parameters)) return null;
      return SourceType(type, input.typeScope?.unit ?? d.meta.sourceUnit);
    }

    // Writes the value [code] of the input [name] of [consumers]. [witness]
    // is null when its type is not known.
    void writeInput(
        String name, ParseSourceSpan span, String code, String? witness, List<ScopeEntry<DirectiveMeta>> consumers,
        [String? type]) {
      binding(code, (variable, prev) {
        // A value of unknown type is cast to the type of the input.
        final v = witness == null ? 'ngx.typedValue($variable)' : variable;
        // Inputs are written untracked (Angular's writeToDirectiveInput):
        // setters and input signals may read or write signals.
        if (consumers.length == 1) {
          final d = consumers.single;
          final input = d.meta.inputByBinding(name)!;
          if (input.isSignal && _recordChange(host, d, input, prev, variable) == null) {
            update.line(comp.spannedAt(
                '${host.instanceOf(d)}.${input.classPropertyName}.applyValueUntracked($v);', span));
            if (identical(d, host.component)) update.line('${host.componentField}.markInputChanged();');
            return;
          }
        }
        update.line('final c$variable = ngx.setActiveConsumer(null);');
        update.block('try', () {
          for (final d in consumers) {
            final input = d.meta.inputByBinding(name)!;
            var value = v;
            var previous = prev;
            if (input.hasDecoratorTransform) {
              value = next('v');
              update.line(comp.spannedAt('final $value = ${_transformed(d, input, v)};', span));
              previous = 'identical($prev, ngx.unset) ? null : ${_transformed(d, input, 'ngx.typedValue($prev)')}';
            }
            final rec = _recordChange(host, d, input, previous, identical(value, v) ? variable : value);
            if (rec != null) update.line(rec);
            update.line(comp.spannedAt(_assignInput(host.instanceOf(d), input, value), span));
            if (identical(d, host.component)) update.line('${host.componentField}.markInputChanged();');
          }
        }, close: '} finally {');
        update.indent(() => update.line('ngx.setActiveConsumer(c$variable);'));
        update.line('}');
      }, name, type);
    }

    // Writes the binding [b] to the inputs of [consumers].
    void directiveInput(t.BoundAttribute b, List<ScopeEntry<DirectiveMeta>> consumers) {
      late String code;
      String? witness;
      final type = consumers.length == 1 && b.type == e.BindingType.Property ? contextType(b, consumers.single) : null;
      final uses = comp.recordLocals(() {
        if (b.type == e.BindingType.TwoWay) {
          (code, witness) = _twoWayValue(b.value, host.injector);
        } else {
          code = witness = type?.name == 'Map'
              ? value(b.value, host.injector ?? 'injector', mapContext: true)
              : _i18nBindingValue(b, host.injector ?? 'injector');
        }
      });
      final fixed = !comp.meta.isCompat && b.type == e.BindingType.Property && (b.name == 'class' || b.name == 'style')
          ? staticAttr(b.name)
          : '';
      if (fixed.isNotEmpty) code = witness = 'ngx.withStaticStyling(${dartString(fixed)}, $code)';
      for (final d in consumers) {
        final site = host.typeCtorSites[d];
        if (site != null && witness != null) site.bind(d.meta.inputByBinding(b.name)!, witness!, uses);
      }
      writeInput(b.name, b.sourceSpan, code, witness, consumers,
          type == null ? null : comp.scope.sourceText(type.unit, type.text));
    }

    bool isInput(t.BoundAttribute b) => b.type == e.BindingType.Property || b.type == e.BindingType.TwoWay;

    if (comp.meta.isCompat) {
      // AngularDart: ngcompiler writes the inputs of each directive in turn
      // (`bindDirectiveInputs`), in the order the directive declares them
      // (`_SortInputsVisitor`: superclasses first, then for each class its
      // fields before its setters), the immutable ones (attributes, literals, exports,
      // final fields and methods of the component: `isImmutable`) first,
      // whatever the template order: `[dataSource]="rows" [labelKey]="'name'"`
      // sets labelKey before dataSource.
      // TODO(compat): ngcompiler writes the DOM properties of a view's
      // elements after the inputs of all its directives (and the content
      // checks), not element by element; and an input redeclared by a
      // subclass keeps the position of the inherited declaration.
      for (final d in host.all) {
        final declared = d.meta.inputs;
        int order(String name) {
          final input = d.meta.inputByBinding(name)!;
          return declared.indexWhere((i) => identical(i, input));
        }

        void text(t.TextAttribute a) {
          final input = d.meta.inputByBinding(a.name)!;
          final v = _staticInputValue(a, d, input);
          host.typeCtorSites[d]?.bind(input, v, const {});
          writeInput(a.name, a.sourceSpan, v, v, [d]);
        }

        final bound = [
          for (final b in inputs)
            // A literal null is never written.
            if (isInput(b) && d.meta.inputByBinding(b.name) != null && !_isNull(b.value)) b,
        ];
        final immutable = [
          for (final a in attributes)
            if (a is t.TextAttribute && !_isI18nAttr(a.name) && d.meta.inputByBinding(a.name) != null)
              (order(a.name), () => text(a)),
          for (final b in bound)
            if (_isImmutable(b.value)) (order(b.name), () => directiveInput(b, [d])),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        final others = [
          for (final b in bound)
            if (!_isImmutable(b.value)) (order(b.name), () => directiveInput(b, [d])),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        for (final (_, write) in [...immutable, ...others]) {
          write();
        }
      }
    }

    for (final b in inputs) {
      switch (b.type) {
        case e.BindingType.Property:
        case e.BindingType.TwoWay:
          final consumers = [
            for (final d in host.all)
              if (d.meta.inputByBinding(b.name) != null) d,
          ];
          if (consumers.isNotEmpty) {
            // AngularDart directive inputs are written above.
            if (!comp.meta.isCompat) directiveInput(b, consumers);
            continue;
          }
          if ((b.name == 'class' || b.name == 'style') && _isContainer(node, tagName)) continue;
          if (b.name == 'class' && comp.meta.isCompat) {
            // AngularDart writes the whole attribute, as for `[className]`.
            final elc = element();
            binding(value(b.value, host.injector ?? 'injector'), (v, _) => update.line('ngxc.setClasses(r, $elc, $v);'),
                b.name);
            continue;
          }
          if (b.name == 'class' && classStyling != null) {
            final code = value(b.value, host.injector ?? 'injector');
            update.line('$classStyling.setMap($code);');
            continue;
          }
          if (b.name == 'style' && styleStyling != null) {
            final code = value(b.value, host.injector ?? 'injector');
            update.line('$styleStyling.setMap($code);');
            continue;
          }
          // A structural directive that is not imported (`*foo="x"`) is
          // reported as NG8103 or NG8116, warnings by default, as in Angular.
          if (node is t.Template &&
              node.templateAttrs.isNotEmpty &&
              host.directives.isEmpty &&
              !comp.meta.isCompat) {
            continue;
          }
          if (tagName == 'ng-container' || tagName == 'ng-template' || node is t.Template) {
            if (!comp.meta.schemas.contains(NO_ERRORS_SCHEMA)) {
              comp.errorAt(b.sourceSpan, comp.unknownPropertyMessage(b.name, tagName), code: 'NG8002');
            }
            continue;
          }
          // Angular's DomSchemaChecker checks the mapped name (`innerHtml` →
          // `innerHTML`).
          if (!comp.gen._registry
              .hasProperty(tagName, comp.gen._registry.getMappedPropName(b.name), comp.meta.schemas)) {
            comp.errorAt(b.sourceSpan, comp.unknownPropertyMessage(b.name, tagName), code: 'NG8002');
            continue;
          }
          final prop = comp.gen._registry.getMappedPropName(b.name);
          final elc = element();
          // The event half of a two-way binding is a DOM event.
          final bound = b.type == e.BindingType.TwoWay
              ? _twoWayValue(b.value, host.injector).$1
              : _i18nBindingValue(b, host.injector ?? 'injector');
          String sanitized(String v) {
            final code = _sanitize(b.securityContext, v, tagName, b.name, elc);
            return _isImgVideoSrc(b, tagName) ? 'ngx.imgVideoSrc($code)' : code;
          }

          // AngularDart sanitizes the values it writes: a binding that starts
          // as null writes nothing.
          final late = comp.meta.isCompat;
          // `[aria-label]` without an input is an attribute (Angular's
          // `ɵɵariaProperty`).
          binding(
              late ? bound : sanitized(bound),
              (v, _) => update.line(isAriaAttribute(b.name)
                  ? 'ngx.setAttributeValue(r, $elc, ${dartString(b.name)}, $v);'
                  : 'r.setProperty($elc, ${dartString(prop)}, ${late ? sanitized(v) : v});'),
              b.name);
        case e.BindingType.Attribute:
          final (ns, local) = splitNsName(b.name, false);
          if (_isContainer(node, tagName)) {
            // Rejected when the binding is evaluated, as in Angular.
            update.line("throw StateError('Attempted to set attribute `$local` on a container node. "
                "Host bindings are not valid on ng-container or ng-template.');");
            continue;
          }
          final elc = element();
          final conditional = comp.meta.isCompat ? conditionalAttribute(local) : null;
          if (conditional != null) {
            binding(
                condition(b.value, host.injector ?? 'injector'),
                (v, _) => update.line("ngx.setAttributeValue(r, $elc, ${dartString(conditional)}, $v ? '' : null"
                    "${ns == null ? '' : ', ${dartString(ns)}'});"),
                'attr.$local');
            continue;
          }
          String sanitized(String v) {
            final code = _sanitize(b.securityContext, v, tagName, b.name, elc);
            return _isImgVideoSrc(b, tagName) ? 'ngx.unwrapSafeValue($code)' : code;
          }

          final bound = _i18nBindingValue(b, host.injector ?? 'injector');
          final late = comp.meta.isCompat;
          binding(
              late ? bound : sanitized(bound),
              (v, _) => update.line('ngx.setAttributeValue(r, $elc, ${dartString(local)}, ${late ? sanitized(v) : v}'
                  '${ns == null ? '' : ', ${dartString(ns)}'});'),
              'attr.$local');
        // A container node has no styling: Angular ignores these bindings.
        case e.BindingType.Class || e.BindingType.Style when _isContainer(node, tagName):
          break;
        case e.BindingType.Class:
          final code = condition(b.value, host.injector ?? 'injector');
          if (classStyling != null) {
            update.line('$classStyling.setProp(${dartString(b.name)}, $code);');
          } else {
            final elc = element();
            binding(
                code,
                (v, _) => update.line(
                    'if ($v) { $styler.addClass($elc, ${dartString(b.name)}); } else { $styler.removeClass($elc, ${dartString(b.name)}); }'),
                b.name);
          }
        case e.BindingType.Style:
          final code = value(b.value, host.injector ?? 'injector');
          final unit = b.unit == null ? '' : ', ${dartString(b.unit!)}';
          if (styleStyling != null) {
            update.line('$styleStyling.setProp(${dartString(b.name)}, $code$unit);');
          } else {
            final elc = element();
            binding(
                code, (v, _) => update.line('ngx.applyStyleProp($styler, $elc, ${dartString(b.name)}, $v$unit);'), b.name);
          }
        case e.BindingType.LegacyAnimation:
          // `[@trigger]="state"`, `@trigger` and `[@.disabled]`: synthetic
          // properties handled by the animation renderer (Angular's
          // `ɵɵproperty('@trigger', ...)`).
          final elc = element();
          binding(value(b.value, host.injector ?? 'injector'),
              (v, _) => update.line('r.setProperty($elc, ${dartString('@${b.name}')}, $v);'), '@${b.name}');
        case e.BindingType.Animation:
          // `[animate.enter]` / `[animate.leave]`: see [_animations].
          if (node is! t.Element) {
            comp.errorAt(b.sourceSpan, "'${b.name}' can only be used on an element node.", code: 'NG8002');
          }
      }
    }
  }

  static bool _isNull(e.AST ast) {
    final a = _unwrap(ast);
    return a is e.LiteralPrimitive && a.value == null;
  }

  /// Whether ngcompiler considers the AngularDart binding [ast] immutable
  /// (`isImmutable` of its `analyzed_class.dart`): literals, exported
  /// identifiers, `final` / `const` fields and methods of the component and
  /// of the exported classes (`Enum.value`), and `??`, binary operators and interpolations of those.
  bool _isImmutable(e.AST ast) {
    final a = _unwrap(ast);
    if (a is e.LiteralPrimitive || a is e.EmptyExpr) return true;
    if (a is e.Interpolation) return a.expressions.every(_isImmutable);
    if (a is e.Binary && a is! e.Unary) return _isImmutable(a.left) && _isImmutable(a.right);
    if (a is e.PropertyRead && a.receiver is e.ImplicitReceiver && a.receiver is! e.ThisReceiver) {
      final name = a.name;
      // Exports are static reads (resolved before locals and members).
      if (comp.exports.contains(name)) return true;
      if (resolve(name) != null) return false;
      // Methods are torn off once per view; getters are not immutable.
      return comp.gen.memberTypes.isImmutable(comp.meta.sourceUnit, comp.meta.classInfo, name) ?? false;
    }
    if (a is e.PropertyRead) {
      final type = switch (_unwrap(a.receiver)) {
        e.PropertyRead(:final receiver, :final name)
            when receiver is e.ImplicitReceiver && receiver is! e.ThisReceiver && comp.exports.contains(name) =>
          name,
        // `prefix.Class.member`.
        e.PropertyRead(
          receiver: e.PropertyRead(:final receiver, name: final prefix),
          :final name,
        )
            when receiver is e.ImplicitReceiver && receiver is! e.ThisReceiver && comp.exports.contains(prefix) =>
          '$prefix.$name',
        _ => null,
      };
      if (type != null) {
        return comp.gen.memberTypes.isImmutableOf(SourceType(type, comp.meta.sourceUnit), a.name) ?? false;
      }
    }
    return false;
  }

  /// The types that say nothing about the literal given to them.
  static final RegExp _topType = RegExp(r'^\s*(Object\s*\??|dynamic)\s*$');
  static final RegExp _privateName = RegExp(r'(?<![\w$])_\w');

  /// Wraps [code] with the sanitizer for [context] (Angular's ɵɵsanitize*,
  /// chosen as in the template pipeline's `resolve_sanitizers` phase). The
  /// element is known statically, so no tag/property is passed at runtime.
  static bool _isContainer(t.Node node, String tagName) =>
      node is t.Template || tagName == 'ng-container' || tagName == 'ng-template';

  /// Whether [b] is the `src` of an `<img>` or `<video>` that may hold
  /// anything but a string (Angular's `unwrapImgVideoSrcValue`).
  static bool _isImgVideoSrc(t.BoundAttribute b, String tagName) =>
      b.name == 'src' && (tagName == 'img' || tagName == 'video') && _unwrap(b.value) is! e.Interpolation;

  String _sanitize(SecurityContext context, String code, String tagName, String name, String element) {
    switch (context) {
      case SecurityContext.NONE:
        return code;
      case SecurityContext.HTML:
        return 'ngx.sanitizeHtml($code, sanitization)';
      case SecurityContext.STYLE:
        return 'ngx.sanitizeStyle($code, sanitization)';
      case SecurityContext.SCRIPT:
        return 'ngx.sanitizeScript($code, sanitization)';
      case SecurityContext.URL:
        return 'ngx.sanitizeUrl($code, sanitization)';
      case SecurityContext.RESOURCE_URL:
        return 'ngx.sanitizeResourceUrl($code, sanitization)';
      case SecurityContext.ATTRIBUTE_NO_BINDING:
        // Angular reports these bindings at runtime (ɵɵvalidateAttribute):
        // e.g. `<iframe [sandbox]>` neutralizes the iframe and throws NG0910.
        return 'ngx.validateAttribute($code, sanitization, ${dartString(tagName)}, ${dartString(name)}, '
            'element: $element, renderer: r, component: ${comp.meta.name})';
    }
  }

  /// Value of a two-way binding's property side: signals are unwrapped
  /// (`ɵɵtwoWayProperty`).
  /// The value written to the input of a two-way binding, and the
  /// expression typing it for type inference (null when its type is unknown:
  /// a writable signal is unwrapped at runtime).
  (String, String?) _twoWayValue(e.AST ast, String? inj) {
    final target = _unwrap(ast);
    final code = value(ast, inj ?? 'injector');
    if (target is e.PropertyRead && target.receiver is e.ImplicitReceiver && resolve(target.name) == null) {
      if (ViewGenerator.isWritableSignalMember(comp.meta, target.name)) return ('$code()', '$code()');
      if (ViewGenerator.isPlainMember(comp.meta, target.name)) return (code, code);
    } else if (target is e.PropertyRead && target.receiver is e.ImplicitReceiver && !comp.meta.isCompat) {
      // A local can only be a writable signal (see [_handlerCode]).
      return ('ngx.twoWayLocal($code)', 'ngx.twoWayLocal($code)');
    }
    if (_memberOf(target) case MemberType(isMethod: false, :final type?)
        when !comp.gen.memberTypes.isAlias(type)) {
      if (type.isWritableSignal && !type.isNullable) return ('$code()', '$code()');
      if (!type.isSignal && !const {'dynamic', 'Object'}.contains(type.name)) return (code, code);
    }
    // The type of the member is not known here: Angular unwraps
    // `WritableSignal<T>` statically.
    return ('ngx.twoWayValue($code)', null);
  }

  /// Whether [receiver] is the one of `name` or `this.name`.
  static bool _isInstance(e.AST receiver) => receiver is e.ImplicitReceiver || receiver is e.ThisReceiver;

  /// The member the property read [ast] (not of a local) reads, as far as the
  /// declarations tell.
  MemberType? _memberOf(e.AST ast) {
    final types = comp.gen.memberTypes;
    switch (_unwrap(ast)) {
      case e.PropertyRead(:final receiver, :final name) when _isInstance(receiver):
        return types.memberOf(comp.meta.sourceUnit, comp.meta.classInfo, name);
      case e.PropertyRead(:final receiver, :final name) || e.SafePropertyRead(:final receiver, :final name):
        final type = _typeOf(receiver);
        return type == null ? null : types.memberOfType(type, name);
      default:
        return null;
    }
  }

  /// The type of [ast], as far as the declarations tell.
  SourceType? _typeOf(e.AST ast) {
    final a = _unwrap(ast);
    switch (a) {
      case e.NonNullAssert():
        return _typeOf(a.expression);
      case e.PropertyRead() when a.receiver is e.ImplicitReceiver && a.receiver is! e.ThisReceiver:
        final local = lookup(a.name)?.local;
        if (local == null) break;
        final source = local.source;
        final type = source?.view._typeOf(source.ast);
        return source != null && source.isItem ? type?.element : type;
      case e.Call(:final receiver) || e.SafeCall(:final receiver):
        final member = _memberOf(receiver);
        if (member != null && member.isMethod) return member.type;
        final type = member?.type ?? _typeOf(receiver);
        return type != null && type.isSignal ? type.argument(0) : null;
      case e.KeyedRead(:final receiver) || e.SafeKeyedRead(:final receiver):
        final type = _typeOf(receiver);
        return type?.name == 'Map' ? type?.argument(1) : type?.element;
      default:
        break;
    }
    final member = _memberOf(a);
    return member == null || member.isMethod ? null : member.type;
  }

  /// The type of [ast], as far as the declarations tell for certain. Unlike
  /// [_typeOf], it has no effect on the code generated.
  CertainType? certainTypeOf(e.AST ast) {
    final types = comp.certainTypes;
    final a = _unwrap(ast);
    switch (a) {
      case e.NonNullAssert():
        return certainTypeOf(a.expression);
      case e.PropertyRead():
        return _certainRead(a);
      case e.SafePropertyRead():
        final member = _certainMember(a);
        return member == null || member.isMethod ? null : member.type;
      case e.Call(:final receiver):
        final member = _certainMember(_unwrap(receiver));
        if (member != null && member.isMethod) return member.type;
        final result = certainTypeOf(receiver)?.callResult;
        return result == null ? null : types.of(result);
      case e.KeyedRead(:final receiver):
        final type = certainTypeOf(receiver)?.type;
        final entry = type == null ? null : types.entryOf(type);
        return entry == null ? null : types.of(entry);
      default:
        return null;
    }
  }

  CertainType? _certainRead(e.PropertyRead a) {
    if (a.receiver is e.ImplicitReceiver) {
      for (_View? v = this; v != null; v = v.parent) {
        final local = v.locals[a.name];
        if (local == null) continue;
        final source = local.source;
        final type = source?.view.certainTypeOf(source.ast);
        if (type == null) return null;
        if (source!.isItem) {
          final element = type.type == null ? null : comp.certainTypes.elementOf(type.type!);
          return element == null ? null : comp.certainTypes.of(element);
        }
        return type;
      }
    }
    final member = _certainMember(a);
    return member == null || member.isMethod ? null : member.type;
  }

  ({CertainType? type, bool isMethod})? _certainMember(e.AST a) {
    final (receiver, name) = switch (a) {
      e.PropertyRead() => (a.receiver, a.name),
      e.SafePropertyRead() => (a.receiver, a.name),
      _ => (null, ''),
    };
    if (receiver == null) return null;
    final types = comp.certainTypes;
    if (_isInstance(receiver)) {
      if (receiver is e.ImplicitReceiver && _isLocalName(name)) return null;
      return types.member(comp.meta.sourceUnit, comp.meta.classInfo, name);
    }
    final type = certainTypeOf(receiver)?.type;
    final owner = type == null ? null : types.classOf(type);
    return owner == null ? null : types.member(owner.$1, owner.$2, name);
  }

  bool _isLocalName(String name) {
    for (_View? v = this; v != null; v = v.parent) {
      if (v.locals.containsKey(name)) return true;
    }
    return false;
  }

  /// Whether a directive guard gives another type to some reads of this view.
  bool get _hasGuardedTypes {
    for (_View? v = this; v != null; v = v.parent) {
      if (v.narrowings.values.any((n) => n is _GuardNarrowing)) return true;
    }
    return false;
  }

  /// Port of TypeScript's error 2339 for the type-check block of the template.
  void checkMember(e.ASTWithName ast, String name, {required bool isRoot}) {
    if (name.isEmpty || name.startsWith('_') || !comp._typeChecked.add(ast)) return;
    final types = comp.certainTypes;
    final (LibraryNode, DartClassInfo)? owner;
    var typeName = comp.meta.name;
    final receiver = switch (ast) {
      e.PropertyRead(:final receiver) || e.SafePropertyRead(:final receiver) => receiver,
      _ => null,
    };
    if (receiver != null && _isInstance(receiver)) {
      owner = (comp.meta.sourceUnit, comp.meta.classInfo);
    } else {
      final type = receiver == null ? null : certainTypeOf(receiver)?.type;
      owner = type == null ? null : types.classOf(type);
      if (type != null) typeName = type.text.trim().replaceFirst(RegExp(r'\s*\?$'), '');
    }
    if (owner == null || !types.isMissing(comp.meta.library, owner.$1, owner.$2, name)) return;
    if (!isRoot && _hasGuardedTypes) return;
    comp.diagnostic(ast.nameSpan.start, ast.nameSpan.end, missingMemberMessage(name, typeName), code: 'NGX2339');
  }

  static e.AST _unwrap(e.AST ast) {
    var a = ast;
    while (true) {
      if (a is e.ASTWithSource) {
        a = a.ast;
      } else if (a is e.ParenthesizedExpression) {
        a = a.expression;
      } else {
        return a;
      }
    }
  }

  // ----- outputs -------------------------------------------------------------

  /// Port of `checkSplitTwoWayBinding`: the input and the output of a
  /// two-way binding must belong to the same directive.
  void _checkSplitTwoWay(
      t.Node node, t.BoundEvent ev, _Host host, List<ScopeEntry<DirectiveMeta>> outputConsumers) {
    if (outputConsumers.isEmpty && node is! t.Element) return;
    final name = ev.name.endsWith('Change') ? ev.name.substring(0, ev.name.length - 6) : ev.name;
    final inputConsumers = [
      for (final d in host.all)
        if (d.meta.inputByBinding(name) != null) d,
    ];
    if (inputConsumers.isEmpty || inputConsumers.any(outputConsumers.contains)) return;
    String kind(ScopeEntry<DirectiveMeta> d) => d.meta.isComponent ? 'component' : 'directive';
    final input = inputConsumers.first;
    final output = outputConsumers.isEmpty
        ? "the '${(node as t.Element).name}' element"
        : "the '${outputConsumers.first.meta.name}' ${kind(outputConsumers.first)}";
    comp.errorAt(
        ev.sourceSpan,
        "The property and event halves of the two-way binding '$name' are not bound to the same target: the property "
        "half is bound to the '${input.meta.name}' ${kind(input)}, the event half to $output. "
        'Find more at https://angular.dev/guide/templates/two-way-binding',
        code: 'NG8007');
  }

  void _outputs(t.Node node, List<t.BoundEvent> outputs, _Host host, String native, String inj,
      {bool isElement = false}) {
    final listenerInj = host.injector ?? inj;
    for (final ev in outputs) {
      switch (ev.type) {
        case e.ParsedEventType.LegacyAnimation:
          // `(@trigger.start)` / `(@trigger.done)`.
          final body = _handlerBody(ev, listenerInj, isDom: false);
          create.line('ngx.listenLegacyAnimation(this, r, $native, ${dartString('@${ev.name}.${ev.phase}')}, '
              '(\$event) {$body});');
          continue;
        case e.ParsedEventType.Animation:
          // `(animate.enter)` / `(animate.leave)`: see [_animations].
          continue;
        case e.ParsedEventType.Regular:
        case e.ParsedEventType.TwoWay:
          break;
      }
      final consumers = [
        for (final d in host.all)
          if (ev.target == null && d.meta.outputByBinding(ev.name) != null) d,
      ];
      if (ev.type == e.ParsedEventType.TwoWay && !comp.meta.isCompat) _checkSplitTwoWay(node, ev, host, consumers);
      if (consumers.isNotEmpty) {
        if (isElement) _shadowedDomEvent(ev, host, consumers.first, native, listenerInj);
        for (final d in consumers) {
          final output = d.meta.outputByBinding(ev.name)!;
          final source = '${host.instanceOf(d)}.${output.classPropertyName}';
          final body = _handlerBody(ev, listenerInj, isDom: false);
          if (output.kind == OutputKind.stream) {
            final sub = next('sub');
            create.line(
                'final $sub = $source.listen(outputListener($native, ${dartString(ev.name)}, (\$event) {$body}));');
            create.line('addCleanup(() { $sub.cancel(); });');
          } else if (output.kind == OutputKind.unknown) {
            create.line('$source.ngxOutput.listen(this, $native, ${dartString(ev.name)}, (\$event) {$body});');
          } else {
            create.line('listenOutput($source, $native, ${dartString(ev.name)}, (\$event) {$body});');
          }
        }
        continue;
      }
      if (ev.target == null) comp.checkUnclaimedEvent(node, ev, host);
      final target = ev.target == null ? native : dartString(ev.target!);
      final name = comp.meta.isCompat ? keyCodeEventName(ev.name) : ev.name;
      create.line('listen($target, ${dartString(name)}, ${_domHandler(ev, listenerInj)});');
    }
  }

  /// Listens to the DOM event of the same name as the output [ev] is bound to
  /// (Angular adds a native listener for every event binding of an element).
  ///
  /// Angular runs the handler with whatever the DOM event or the output gives
  /// it. `$event` has the type of the output here, so a handler using it only
  /// gets the DOM events when that type accepts them. Outputs not named as an
  /// event of the DOM have no listener: a custom event of that name does not
  /// run their handlers.
  void _shadowedDomEvent(
      t.BoundEvent ev, _Host host, ScopeEntry<DirectiveMeta> consumer, String native, String inj) {
    if (comp.meta.isCompat ||
        ev.type != e.ParsedEventType.Regular ||
        !comp.gen._registry.isKnownEventOfAnyElement(ev.name)) {
      return;
    }
    final handler = _domHandler(ev, inj);
    if (!handler.substring(r'($event)'.length).contains(r'$event')) {
      create.line('listen($native, ${dartString(ev.name)}, $handler);');
      return;
    }
    final output = consumer.meta.outputByBinding(ev.name)!;
    final source = '${host.instanceOf(consumer)}.${output.classPropertyName}';
    if (output.kind == OutputKind.unknown) {
      create.line('$source.ngxOutput.listenAs(this, $native, ${dartString(ev.name)}, $handler);');
      return;
    }
    final method = output.kind == OutputKind.stream ? 'listenAsStream' : 'listenAsOutput';
    create.line('$method($source, $native, ${dartString(ev.name)}, $handler);');
  }

  /// The handler of a DOM event listener: an arrow function returning the
  /// value of a single-expression handler, which [View.listen] turns into
  /// `preventDefault()` when it is `false` (Angular's `wrapListener`), or a
  /// block running the handler's statements.
  String _domHandler(t.BoundEvent ev, String inj) {
    final code = _handlerCode(ev, inj, isDom: true);
    if (code.startsWith(_arrow)) return '(\$event) => ${comp.spannedAt(code.substring(_arrow.length), ev.sourceSpan)}';
    return '(\$event) {${comp.spannedAt(code, ev.sourceSpan)}}';
  }

  /// Marks a [_handlerBody] that is a single expression whose value decides
  /// `preventDefault()` (see [_domHandler]).
  static const _arrow = '=>';

  /// Body of a listener: the handler statements, the two-way write, or
  /// `return false` → preventDefault for DOM events; annotated with the
  /// event binding's span.
  String _handlerBody(t.BoundEvent ev, String inj, {required bool isDom}) =>
      comp.spannedAt(_handlerCode(ev, inj, isDom: isDom), ev.sourceSpan);

  String _handlerCode(t.BoundEvent ev, String inj, {required bool isDom}) {
    // AngularDart: `$event` of a DOM event is the native event, cast to what
    // the handler expects, of `dart:html` or `package:web` alike (ngcompiler
    // casts it to the handler's parameter type). With package:web its members are read from its class (see [webEventClass]):
    // those of JS interop types cannot be read dynamically.
    // The value of an output is cast to what the handler expects (AngularDart
    // templates are not strictly typed; a `Stream<dynamic>` output may feed
    // a `String` parameter).
    final eventVar = !comp.meta.isCompat
        ? r'$event'
        : isDom
            ? compatDomEvent
            : r'ngx.typedValue($event)';
    final eventClass = isDom && comp.meta.isCompat && comp.usesPackageWeb ? webEventClass(ev.name) : null;
    final tr = ExpressionTranslator(scope(inj, eventVar: eventVar, eventClass: eventClass));
    if (ev.type == e.ParsedEventType.TwoWay) {
      final target = _unwrap(ev.handler);
      final code = tr.actionExpression(ev.handler);
      if (target is e.PropertyRead && target.receiver is e.ImplicitReceiver && resolve(target.name) == null) {
        // The output's event type may be wider than the member's (e.g.
        // `ngModelChange` emits `Object?`): cast, as Angular's `any` allows.
        if (ViewGenerator.isWritableSignalMember(comp.meta, target.name))
          return ' $code.set(ngx.typedValue(\$event)); ';
        if (ViewGenerator.isPlainMember(comp.meta, target.name)) return ' $code = ngx.typedValue(\$event); ';
      } else if (target is e.PropertyRead && target.receiver is e.ImplicitReceiver && !comp.meta.isCompat) {
        // Locals are read-only: only a writable signal can be bound, which
        // the parameter type checks (Angular's NG8005).
        return ' ngx.twoWayLocalSet($code, \$event); ';
      }
      if (_memberOf(target) case final member?) {
        // A property without a setter can only hold a writable signal, which
        // the parameter type checks.
        if (member.type case final type? when type.isWritableSignal && !type.isNullable) return ' $code.set(ngx.typedValue(\$event)); ';
        if (member.isReadOnly) return ' ngx.twoWayLocalSet($code, \$event); ';
      }
      return ' if (!ngx.twoWaySet($code, \$event)) { $code = ngx.typedValue(\$event); } ';
    }
    final handler = _unwrap(ev.handler);
    final tearOff = comp.meta.isCompat ? _compatTearOff(handler) : null;
    if (tearOff != null) {
      // ngcompiler's `rewriteTearOff`: `onClick()` or `onClick($event)`,
      // $event cast to the parameter's type.
      final method = tr.actionExpression(handler);
      final type = tearOff.eventType;
      final arg = !tearOff.takesEvent
          ? ''
          : type == null || type == 'dynamic'
              ? eventVar
              : '$eventVar as $type';
      return ' $method($arg); ';
    }
    // AngularDart ignores what the handlers return.
    if (isDom && !comp.meta.isCompat && handler is! e.Chain && handler is! e.EmptyExpr) {
      // A single expression: its value is returned (see [_domHandler]).
      return '$_arrow${tr.actionExpression(handler)}';
    }
    return ' ${tr.statements(ev.handler).join(' ')} ';
  }

  /// AngularDart dialect (ngcompiler's `rewriteTearOff`): whether the event
  /// [handler] names a method of the component (`(click)="onClick"`), which
  /// is then called, with `$event` when it has positional parameters. Null
  /// for other handlers.
  ({bool takesEvent, String? eventType})? _compatTearOff(e.AST handler) {
    if (handler is! e.PropertyRead || handler.receiver is! e.ImplicitReceiver) return null;
    final method = comp.meta.instanceMethods[handler.name];
    if (method == null || resolve(handler.name) != null) return null;
    return method;
  }

  // ----- content projection --------------------------------------------------

  /// Generates the content of a component and renders it with its
  /// projection slots. Content inside an i18n block ([i18n]) is attached by
  /// the block: the component is rendered after the block's `end()` and the
  /// returned route hands the content to the slots.
  ///
  /// The content of a Shadow DOM component ([native] is its host element) is
  /// also attached to the host element (see [_ShadowContentParent]).
  String? _projectContent(
      List<t.Node> children, ScopeEntry<DirectiveMeta> component, _Host host, String native, String inj,
      {_I18nParent? i18n}) {
    final meta = component.meta as ComponentMeta;
    final selectors = comp.gen.contentSelectorsOf(meta);
    final cf = host.componentField!;
    final shadow = meta.encapsulation == Encapsulation.shadowDom ||
        meta.encapsulation == Encapsulation.experimentalIsolatedShadowDom;
    // i18n content of a Shadow DOM component: the route attaches each item
    // to the host element.
    final attachRouted =
        shadow ? ' ngx.insertProjectable(nr, $native, item);' : '';
    if (selectors.isEmpty) {
      if (i18n != null) {
        _nodes(children, i18n, inj);
        i18n.block.postEnd.add('$cf.renderView();');
        return shadow ? '(Object item, int ph) {$attachRouted }' : '(Object item, int ph) {}';
      }
      _nodes(children, shadow ? _ShadowContentParent(native, null) : _DetachedParent(), inj);
      create.line('$cf.renderView();');
      return null;
    }
    // Slot matchers (Angular's `matchingProjectionSlotIndex`).
    final wildcard = selectors.lastIndexOf('*');
    final matchers = <SelectorMatcher<int>>[];
    for (var i = 0; i < selectors.length; i++) {
      final m = SelectorMatcher<int>();
      if (selectors[i] != '*') {
        try {
          m.addSelectables(CssSelector.parse(selectors[i], angularDart: meta.isCompat), i);
        } on Object {
          // Reported when compiling the child component.
        }
      }
      matchers.add(m);
    }
    int slotOfSelector(CssSelector? selector) {
      if (selector != null) {
        for (var i = 0; i < selectors.length; i++) {
          if (i == wildcard) continue;
          if (matchers[i].match(selector, null)) return i;
        }
      }
      return wildcard;
    }

    int slotOf(t.Node node) => slotOfSelector(_projectionSelector(node));
    // Each branch of a control flow block is projected on its own.
    List<(t.Node, int)>? slotsOf(t.Node node) => switch (node) {
          t.IfBlock(:final branches) => [for (final b in branches) (b, slotOfSelector(_branchSelector(b.children)))],
          t.SwitchBlock(:final groups) => [for (final g in groups) (g, slotOfSelector(_branchSelector(g.children)))],
          t.ForLoopBlock(:final children, :final empty) => [
              (node, slotOfSelector(_branchSelector(children))),
              if (empty != null) (empty, slotOfSelector(_branchSelector(empty.children))),
            ],
          t.BoundaryBlock(:final children, :final errorBlocks) => [
              (node, slotOfSelector(_branchSelector(children))),
              for (final e in errorBlocks) (e, slotOfSelector(_tagLessSelector())),
            ],
          _ => null,
        };

    final slotVars = <String>[];
    for (var i = 0; i < selectors.length; i++) {
      final s = next('s');
      slotVars.add(s);
      create.line('final $s = <Object>[];');
    }
    if (i18n != null) {
      _nodes(children, i18n, inj);
      i18n.block.postEnd.add('$cf.renderView([${slotVars.join(', ')}]);');
      return _i18nRoute(i18n.block, children, slotOf, slotsOf, slotVars, slotOfSelector(_tagLessSelector()), attachRouted);
    }
    _Parent parentOf(int slot) {
      if (shadow) return _ShadowContentParent(native, slot < 0 ? null : slotVars[slot]);
      return slot < 0 ? _DetachedParent() : _SlotParent(slotVars[slot]);
    }

    _Parent parentFor(t.Node child) {
      if (comp.meta.isCompat && child is t.Element && child.name == 'ng-container') {
        return _ProjectedContainerParent(parentOf(wildcard), parentFor);
      }
      final slots = [for (final (_, slot) in slotsOf(child) ?? const <(t.Node, int)>[]) slot];
      return switch (slots.toSet().length) {
        0 => parentOf(slotOf(child)),
        1 => parentOf(slots.first),
        _ => _BranchParent([for (final slot in slots) parentOf(slot)]),
      };
    }

    for (final child in children) {
      _node(child, parentFor(child), inj);
    }
    create.line('$cf.renderView([${slotVars.join(', ')}]);');
    return null;
  }

  /// The selector used to match [node] against `<ng-content select>`:
  /// `ngProjectAs`, or the element/template/`<ng-content>` itself.
  /// Null for an invalid `ngProjectAs`.
  CssSelector? _projectionSelector(t.Node node) {
    List<t.TextAttribute> attrs = const [];
    if (node is t.Element) attrs = node.attributes;
    if (node is t.Template) attrs = node.attributes;
    if (node is t.Content) attrs = node.attributes;
    for (final a in attrs) {
      if (a.name == 'ngProjectAs') {
        try {
          return CssSelector.parse(a.value).first;
        } on Object {
          return null;
        }
      }
    }
    if (node is t.Element) return createCssSelectorFromNode(node);
    if (node is t.Template) return _templateProjectionSelector(node);
    if (node is t.Content) {
      // Angular's projection TNode: no tag name, the attributes of the
      // `<ng-content>` but `select` (`removeContentSelectors`).
      final selector = _tagLessSelector();
      for (final a in node.attributes) {
        if (a.name != 'select') _addProjectionAttribute(selector, a.name, a.value);
      }
      return selector;
    }
    return _tagLessSelector();
  }

  /// The selector of a branch of a control flow block: the one of its single
  /// root element, if any (`ingestControlFlowInsertionPoint`).
  CssSelector? _branchSelector(List<t.Node> children) {
    final roots = [
      for (final c in children)
        // It doesn't matter where comments and @let declarations end up.
        if (!(c is t.Comment || c is t.LetDeclaration || _isDroppedWhitespace(c))) c,
    ];
    return switch (roots) {
      [final t.Element root] => _projectionSelector(root),
      [final t.Template root] when root.tagName != null => _projectionSelector(root),
      _ => _tagLessSelector(),
    };
  }

  bool _isDroppedWhitespace(t.Node node) =>
      !comp.meta.preserveWhitespaces && node is t.Text && node.value.trim().isEmpty;

  /// The selector of nodes without tag name nor attributes (text nodes, ICUs
  /// and blocks): only selectors made of `:not()` match them.
  static CssSelector _tagLessSelector() => CssSelector()..setElement('');

  /// The selector of a template node in projection mode: Angular's runtime
  /// matches `<ng-content select>` with the TNode of the template, whose tag
  /// name and attributes are those of the element of a structural template
  /// (`<a *ngIf="x" item>` is `a[item]`): its static attributes and the names
  /// of its bindings, not the template attributes (`findAttrIndexInNode`
  /// stops at `AttributeMarker.Template` in projection mode; the consts come
  /// from `ingestTemplateBindings`). A plain `<ng-template>` is matched with
  /// its own attributes and bindings.
  CssSelector _templateProjectionSelector(t.Template n) {
    final tag = n.tagName == null ? null : splitNsName(n.tagName!).$2;
    if (tag == 'ng-template') return createCssSelectorFromNode(n);
    final selector = CssSelector();
    // `<ng-template *dir>` has no tag name.
    if (tag != null) selector.setElement(tag);
    for (final a in n.attributes) {
      if (!isI18nAttribute(a.name)) _addProjectionAttribute(selector, a.name, a.value);
    }
    for (final i in n.inputs) {
      switch (i.type) {
        case e.BindingType.Property || e.BindingType.Class || e.BindingType.Style || e.BindingType.TwoWay:
          _addProjectionAttribute(selector, i.name, '');
        default:
      }
    }
    for (final o in n.outputs) {
      if (o.type != e.ParsedEventType.LegacyAnimation) _addProjectionAttribute(selector, o.name, '');
    }
    return selector;
  }

  /// Adds attribute [name] to [selector], with its classes for `class` (see
  /// [createCssSelectorFromNode]).
  static void _addProjectionAttribute(CssSelector selector, String name, String value) {
    selector.addAttribute(splitNsName(name, false).$2, value);
    if (name.toLowerCase() == 'class') {
      for (final className in value.trim().split(RegExp(r'\s+'))) {
        selector.addClassName(className);
      }
    }
  }

  /// AngularDart: the references to an `<ng-content>` and the view queries
  /// that select it, by a reference or by `NgContentRef` (ngcompiler
  /// `visitNgContent`: an `<ng-content>` without references is not selected).
  void _contentReferences(t.Content n, int slot) {
    final ref = next('_nc');
    fields.add('late final ngxc.NgContentRef $ref = ngxc.NgContentRef($componentPath, $slot);');
    for (final r in n.references) {
      final field = _refFields[r]!;
      if (r.value.isNotEmpty) {
        comp.errorAt(r.sourceSpan, 'No directive found with exportAs \'${r.value}\'.', code: 'NG8003');
        fields.add('late final Object? $field = null;');
        continue;
      }
      fields.add('late final ngxc.NgContentRef $field = $ref;');
    }
    final names = {for (final r in n.references) r.name};
    final values = <int, List<String>>{
      for (final q in _activeQueries())
        if ((q.readName == null || q.readName == 'NgContentRef') &&
            (q.refNames?.any(names.contains) ?? q.typeName == 'NgContentRef'))
          q.id: [ref],
    };
    if (values.isNotEmpty) queryEntries.add(_QMatch(values));
  }

  void _content(t.Content n, _Parent parent, String inj) {
    final slot = comp.info?.contentSlots[n];
    if (slot == null) return;
    if (n.references.isNotEmpty) _contentReferences(n, slot);
    if (parent is _I18nParent && n.i18n is i18n.TagPlaceholder) {
      _i18nContent(n, parent, slot);
      return;
    }
    final cv = componentPath;
    final project = parent.project(cv, slot);
    final fallback = [
      for (final c in n.children)
        if (!(c is t.Comment || (c is t.Text && c.value.trim().isEmpty))) c,
    ];
    if (fallback.isEmpty) {
      if (project != 'false') create.line('$project;');
      return;
    }
    // Fallback content (`<ng-content>fallback</ng-content>`), rendered in
    // an embedded view when nothing is projected.
    final view = comp.newView(this, 'Fallback', _ViewKind.embedded);
    view._inheritInjector(inj);
    view.build(n.children, _RootParent());
    final has = next('p');
    create.line('final $has = $project;');
    final anchor = next('a');
    create.line("final $anchor = nr.createComment('');");
    final a = parent.append(anchor);
    if (a.isNotEmpty) create.line(a);
    final c = next('_c');
    fields.add('late final ngx.ConditionalContainer $c;');
    final factory = next('_fb');
    create.line('addContainer($c = ngx.ConditionalContainer(this, $anchor, ${_branchFactoryRef(factory)}));');
    _branchFactory(factory, [view]);
    create.line('if (!$has) $c.branch(0);');
    queryEntries.add(_QViews('$c.views', [view], register: c));
  }

  // ----- templates -----------------------------------------------------------

  void _inheritInjector(String inj) {
    if (inj != 'injector') injectorOverride = inj;
  }

  void _template(t.Template n, _Parent parent, String inj) {
    final isInline = n.tagName != null && n.tagName != 'ng-template';
    final matched = comp.match(n);
    for (final m in matched) {
      if (m.meta.isComponent) {
        comp.errorAt(n.startSourceSpan, 'Components cannot be used on <ng-template>', code: 'NG0300');
      }
    }
    final selected = [
      for (final m in matched)
        if (!m.meta.isComponent) m
    ];
    final directives = [...comp.hostDirectivesOf(n, null, selected).$2, ...selected];
    final anchor = next('a');
    create.line("final $anchor = nr.createComment('');");
    // Inside an i18n block the anchor is the template's placeholder.
    final i18nPlaceholder = parent is _I18nParent && (n.i18n is i18n.TagPlaceholder || n.i18n is i18n.BlockPlaceholder);
    if (!i18nPlaceholder) {
      final a = parent.append(anchor);
      if (a.isNotEmpty) create.line(a);
    }

    final view = comp.newView(this, 'Template', _ViewKind.template);
    // A TemplateRef exists when something can render the template: its
    // directives, a template reference, or a query reading it.
    final needsRef = directives.isNotEmpty ||
        n.references.isNotEmpty ||
        _activeQueries(directives).any((q) => _queryMatchKinds(q, n, directives, isTemplate: true).isNotEmpty);
    String? tplRef;
    if (needsRef) {
      tplRef = next('_tpl');
      fields.add('late final ngx.TemplateRef<Object?> $tplRef;');
    }
    final staticAttrs = isInline
        ? [
            for (final x in n.templateAttrs)
              if (x is t.TextAttribute) x
          ]
        : n.attributes;
    final boundInputs = isInline
        ? [
            for (final x in n.templateAttrs)
              if (x is t.BoundAttribute) x
          ]
        : n.inputs;
    final host = _instantiate(
      node: n,
      native: anchor,
      component: null,
      directives: directives,
      inj: inj,
      staticAttrs: staticAttrs,
      anchorContainer: true,
      embeddedTemplate: true,
      bindingNames: _bindingNames(boundInputs, staticAttrs),
      // The TemplateRef exists before the template's directives are created
      // (they inject it).
      beforeDirectives: (nodeInjector) {
        if (tplRef == null) return;
        create.line('$tplRef = ngx.TemplateRef<Object?>(this, (c) => ${view.typeName}(this, c), '
            'elementRef: ngx.ElementRef($anchor), injector: ${nodeInjector ?? inj});');
        if (nodeInjector != null) {
          create.line('$nodeInjector.templateRef = $tplRef;');
          if (directives.isNotEmpty) create.line('$tplRef.declarationContainer = $nodeInjector.viewContainer;');
        }
      },
    );
    view._inheritInjector(host.injector ?? inj);
    _templateVariables(n, view, host, directives);
    _templateGuards(view, host, directives, boundInputs, inj);
    _references(n.references, host, elementNative: null, templateRef: tplRef, containerAnchor: anchor);
    comp.checkHost(n, host);
    _staticInputs(staticAttrs, host);
    _inputs(n, boundInputs, host, anchor, tagName: 'ng-template', attributes: staticAttrs);
    // The outputs of a structural template are those of its element, hoisted
    // for directive matching only: the element listens to them (Angular's
    // `ingestTemplateBindings` creates listeners for `<ng-template>` only).
    if (!isInline) _outputs(n, n.outputs, host, anchor, inj);
    _preOrderHooks(host);
    final hostQueries = _enterQueryNode(n, host, native: anchor, inj: inj, tplRef: tplRef, transparent: true);
    final isPlain = splitNsName(n.tagName ?? '').$2 == 'ng-template';
    final i18nMessage = n.i18n;
    if (i18nPlaceholder) {
      _i18nBuild(view, n.children, parent, n, n.i18n, anchor, structural: !isPlain);
    } else if (isPlain && i18nMessage is i18n.Message) {
      // `<ng-template i18n>`: the template's content is the block (structural directive templates
      // leave the block to the element they wrap).
      view._i18nBuildRoot(n.children, i18nMessage);
    } else {
      view.build(n.children, _RootParent());
    }
    _leaveQueryNode(hostQueries);
    _recordCompatDestroy(host);
    if (tplRef != null) queryEntries.add(_QViews('$tplRef.attachedViews', [view], register: tplRef));
  }

  /// Template variables (`let-x="name"`) of [n], read from the context of
  /// [view].
  ///
  /// When a directive on the template declares `ngTemplateContextGuard`
  /// (Angular's template context guard, which narrows the TCB's `ctx`), the
  /// variables are read, typed, from the guard's result:
  /// `NgForOf.ngTemplateContextGuard(declaration._d1, context).$implicit`,
  /// with `!` for members declared `NonNullInTemplate<T>`. Otherwise the
  /// context is unknown (an object, or a map from `[ngTemplateOutletContext]`)
  /// and they are read dynamically.
  void _templateVariables(t.Template n, _View view, _Host host, List<ScopeEntry<DirectiveMeta>> directives) {
    // TODO(typed-templates): Angular intersects the context types of several
    // guarding directives; the first one types the context here.
    ScopeEntry<DirectiveMeta>? guarded;
    for (final d in directives) {
      if (d.meta.contextGuard != null) {
        guarded = d;
        break;
      }
    }
    final declared = <String>{};
    for (final v in n.variables) {
      if (!declared.add(v.name) && !comp.meta.isCompat) {
        comp.errorAt(v.sourceSpan,
            "Cannot redeclare variable '${v.name}' as it was previously declared elsewhere for the same template.",
            code: 'NG8006');
        continue;
      }
      final name = v.value.isEmpty ? r'$implicit' : v.value;
      final field = 'v\$${v.name}';
      if (guarded != null && _isIdentifier(name)) {
        final guard = guarded.meta.contextGuard!;
        final dir = host.directiveFields[guarded]!.$1;
        final read = '.$name${guard.nonNullMembers.contains(name) ? '!' : ''}';
        final ref = '${guarded.classRef}.ngTemplateContextGuard';
        view.locals[v.name] = _Local(field,
            relocate: (path) => '$ref(${path}declaration.$dir, ${path}context)$read',
            site: host.typeCtorSites[guarded]);
        continue;
      }
      final read = _isIdentifier(name) ? '(dynamic c) => c.$name' : '(dynamic c) => null';
      view.extraMembers.add('dynamic get $field => ngx.contextRead(context, ${dartString(name)}, $read);');
      view.locals[v.name] = _Local(field);
    }
  }

  /// Template guards of the directives on a template (Angular's
  /// `TcbTemplateBodyOp.addDirectiveGuards`): `ngTemplateGuard_<input>`
  /// narrows the expression bound to `<input>` in the template's body.
  void _templateGuards(
      _View view, _Host host, List<ScopeEntry<DirectiveMeta>> directives, List<t.BoundAttribute> inputs, String inj) {
    for (final d in directives) {
      d.meta.templateGuards.forEach((inputName, kind) {
        t.BoundAttribute? bound;
        for (final b in inputs) {
          if (b.name == inputName && (b.type == e.BindingType.Property || b.type == e.BindingType.TwoWay)) {
            bound = b;
            break;
          }
        }
        if (bound == null) return;
        final tr = ExpressionTranslator(scope(inj));
        switch (kind) {
          case TemplateGuardKind.binding:
            for (final key in tr.whenTruthy(bound.value)) {
              view.narrowings[key] = const _NonNullNarrowing();
            }
          case TemplateGuardKind.invocation:
            final key = tr.pathKey(bound.value);
            if (key != null) {
              view.narrowings[key] =
                  _GuardNarrowing('${d.classRef}.ngTemplateGuard_$inputName', this, host.directiveFields[d]!.$1);
            }
        }
      });
    }
  }

  static final RegExp _identifierRe = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');
  static bool _isIdentifier(String s) => _identifierRe.hasMatch(s);

  // ----- control flow --------------------------------------------------------

  String _anchor(_Parent parent) {
    final anchor = next('a');
    _createNode(parent, 'appendAnchor', null, assign: 'final $anchor');
    return anchor;
  }

  /// Emits the creation instruction [instruction] (a [View] method:
  /// `appendElement`, `appendText`, `appendAnchor`) of a node attached to
  /// [parent], with [args] after the parent. The node is assigned to
  /// [assign] (a declaration or a field) when given.
  void _createNode(_Parent? parent, String instruction, String? args, {String? assign}) {
    final native = parent?.native;
    final call = '$instruction(nr, ${native ?? 'null'}${args == null ? '' : ', $args'})';
    if (assign == null) {
      if (native != null || parent == null) {
        create.line('$call;');
        return;
      }
      final a = parent.append(call);
      if (a.isNotEmpty) create.line(a);
      return;
    }
    create.line('$assign = $call;');
    if (native == null && parent != null) {
      final a = parent.append(assign.startsWith('final ') ? assign.substring(6) : assign);
      if (a.isNotEmpty) create.line(a);
    }
  }

  void _ifBlock(t.IfBlock n, _Parent parent, String inj) {
    final anchors = _branchAnchors(parent, [for (final br in n.branches) br.i18n]);
    final anchor = anchors?.first ?? _anchor(parent);
    final c = next('_c');
    final factory = next('_if');
    fields.add('late final ngx.ConditionalContainer $c;');
    create.line('addContainer($c = ngx.ConditionalContainer(this, $anchor, ${_branchFactoryRef(factory)}'
        '${anchors == null ? '' : ', [${anchors.join(', ')}]'}));');
    final branchViews = <String>[];
    final branchViewObjects = <_View>[];
    final b = next('b');
    update.line('final int $b;');
    var first = true;
    var hasElse = false;
    // Like Angular's `TcbIfBlockOp` guards: a branch is narrowed by its own
    // expression being truthy and by the preceding ones being falsy.
    final narrowing = ExpressionTranslator(scope(inj));
    final previousFalsy = <String>{};
    for (var i = 0; i < n.branches.length; i++) {
      final br = n.branches[i];
      final view = comp.newView(this, 'If', _ViewKind.embedded);
      view._inheritInjector(inj);
      final branchExpression = br.expression;
      for (final key in {...previousFalsy, if (branchExpression != null) ...narrowing.whenTruthy(branchExpression)}) {
        view.narrowings[key] = const _NonNullNarrowing();
      }
      if (branchExpression != null) previousFalsy.addAll(narrowing.whenFalsy(branchExpression));
      branchViews.add(view.typeName);
      branchViewObjects.add(view);
      final expr = br.expression;
      if (expr == null) {
        hasElse = true;
        update.block(first ? '' : 'else', () => update.line('$b = $i;'));
      } else {
        String cond;
        final alias = br.expressionAlias;
        if (alias != null) {
          final f = next('_ifv');
          late final String code;
          final uses = comp.recordLocals(() => code = value(expr, inj));
          fields.add('late var $f = $code;');
          cond = 'ngx.truthy($f = $code)';
          view.fields.add('late var v\$${alias.name} = declaration.$f!;');
          view.updatePrologue.add('v\$${alias.name} = declaration.$f!;');
          view.locals[alias.name] = _Local('v\$${alias.name}', source: (ast: expr, view: this, isItem: false))
            ..uses.addAll(uses);
        } else {
          cond = condition(expr, inj);
        }
        update.block('${first ? '' : 'else '}if ($cond)', () => update.line('$b = $i;'));
      }
      first = false;
      _i18nBuild(view, br.children, parent, br, br.i18n, anchors?[i]);
    }
    if (!hasElse) {
      if (first) {
        update.line('$b = -1;');
      } else {
        update.block('else', () => update.line('$b = -1;'));
      }
    }
    update.line('$c.branch($b);');
    _branchFactory(factory, branchViewObjects);
    queryEntries.add(_QViews('$c.views', branchViewObjects, register: c));
  }

  // ----- @defer ---------------------------------------------------------------

  /// Port of the `@defer` ingestion (ingest.ts `ingestDeferBlock`) and of the
  /// trigger target resolution (`resolveDeferTargetNames`), emitting a
  /// `ngx.DeferBlock` and its trigger instructions.
  ///
  /// The dependencies only `@defer` blocks use are loaded by the block's
  /// dependency function (`deferred as` imports, see
  /// `ngx/deferred_dependencies.dart`).
  void _deferBlock(t.DeferredBlock n, _Parent parent, String inj) {
    final anchor = _anchor(parent);
    final c = next('_c');
    final factory = next('_df');
    final details = next('_dd');

    // The root element of the placeholder is the target of DOM triggers
    // without reference (validated like Angular's type checker).
    final placeholderBlock = n.placeholder;
    t.Element? placeholderRoot;
    final implicitTriggers = [
      for (final triggers in [n.triggers, n.prefetchTriggers])
        for (final trigger in [triggers.hover, triggers.interaction, triggers.viewport])
          if (trigger != null && _deferTriggerReference(trigger) == null) trigger,
    ];
    if (implicitTriggers.isNotEmpty) {
      if (placeholderBlock == null) {
        for (final trigger in implicitTriggers) {
          comp.errorAt(trigger.sourceSpan,
              'Trigger with no target can only be placed on an @defer that has a @placeholder block',
              code: 'NG8019');
        }
      } else {
        t.Node? root;
        var single = true;
        for (final child in placeholderBlock.children) {
          if (!comp.meta.preserveWhitespaces && child is t.Text && child.value.trim().isEmpty) continue;
          if (root == null) {
            root = child;
          } else {
            single = false;
            break;
          }
        }
        if (single && root is t.Element) {
          placeholderRoot = root;
        } else {
          for (final trigger in implicitTriggers) {
            comp.errorAt(
                trigger.sourceSpan,
                'Trigger with no target can only be placed on an @defer that has a '
                '@placeholder block with exactly one root element node',
                code: 'NG8020');
          }
        }
      }
    }

    _View subView(List<t.Node> children, String suffix, i18n.I18nMeta? i18nMeta, {t.Element? trigger}) {
      final view = comp.newView(this, suffix, _ViewKind.embedded);
      view._inheritInjector(inj);
      if (trigger != null) view._triggerFields[trigger] = view.next('_te');
      // Inside an i18n block each sub-block has an (inert) anchor placed by the message, while its
      // content renders at the block's anchor, appended after the message (like Angular).
      _i18nBuild(view, children, parent, n, i18nMeta, _i18nBlockAnchor(parent, i18nMeta));
      return view;
    }

    final main = subView(n.children, 'Defer', n.i18n);
    final loading = n.loading == null ? null : subView(n.loading!.children, 'DeferLoading', n.loading!.i18n);
    final placeholder = placeholderBlock == null
        ? null
        : subView(placeholderBlock.children, 'DeferPlaceholder', placeholderBlock.i18n, trigger: placeholderRoot);
    final error = n.error == null ? null : subView(n.error!.children, 'DeferError', n.error!.i18n);

    final args = <String>[
      if (placeholder != null) 'hasPlaceholder: true',
      if (loading != null) 'hasLoading: true',
      if (error != null) 'hasError: true',
      if (placeholderBlock?.minimumTime != null) 'placeholderMinimumTime: ${placeholderBlock!.minimumTime!.round()}',
      if (n.loading?.minimumTime != null) 'loadingMinimumTime: ${n.loading!.minimumTime!.round()}',
      if (n.loading?.afterTime != null) 'loadingAfterTime: ${n.loading!.afterTime!.round()}',
      if (n.hydrateTriggers.keys.isNotEmpty) 'hasHydrateTriggers: true',
      if (comp.scope.deferBlockDependencies[n] case final libraries?)
        'dependencyResolverFn: ${defer_usage.deferDependencyResolver(libraries)}',
      'componentName: ${dartString(comp.meta.name)}',
    ];
    extraMembers.add('static final $details = ngx.DeferBlockDetails(${args.join(', ')});');
    String viewOf(_View? v) => v == null ? 'null' : '${v.typeName}(this)';
    extraMembers.add('ngx.View? $factory(ngx.DeferBlockState state) => switch (state) {\n'
        '        ngx.DeferBlockState.placeholder => ${viewOf(placeholder)},\n'
        '        ngx.DeferBlockState.loading => ${viewOf(loading)},\n'
        '        ngx.DeferBlockState.complete => ${viewOf(main)},\n'
        '        ngx.DeferBlockState.error => ${viewOf(error)},\n'
        '      };');
    fields.add('late final ngx.DeferBlock $c;');
    create.line('addContainer($c = ngx.DeferBlock(this, $anchor, $details, $factory));');

    // Instruction order of Angular's ingestion: `on` triggers in the
    // creation pass (regular, then prefetch, then the default `on idle`),
    // `when` triggers in the update pass.
    String target(t.DeferredTrigger trigger) {
      final reference = _deferTriggerReference(trigger);
      final named = reference == null ? '' : ', hasReference: true';
      if (reference == null) {
        final field = placeholderRoot == null ? null : placeholder!._triggerFields[placeholderRoot];
        // Invalid placeholder (reported above): the trigger never resolves.
        if (field == null) return '() => null, hasReference: false';
        return '() => ($c.placeholderView as ${placeholder!.typeName}?)?.$field, hasReference: false, inPlaceholder: true';
      }
      // The placeholder's root view first, then this view and its parents
      // (Angular's `resolveDeferTargetNames`).
      final inPlaceholder = placeholder?._triggerTargets[reference];
      if (inPlaceholder != null) {
        final field = placeholder!._triggerFields[inPlaceholder];
        return '() => ($c.placeholderView as ${placeholder.typeName}?)?.$field$named, inPlaceholder: true';
      }
      var prefix = '';
      _View? v = this;
      while (v != null) {
        final el = v._triggerTargets[reference];
        if (el != null) return '() => $prefix${v._triggerFields[el]}$named';
        prefix = '${prefix}declaration.';
        v = v.parent;
      }
      comp.errorAt(
          trigger.sourceSpan,
          'Trigger cannot find reference "$reference".\nCheck that an element with #$reference exists in the same '
          "template and it's accessible from the @defer block.\nDeferred blocks can only access triggers in same "
          'view, a parent embedded view or the root view of the @placeholder block.',
          code: 'NG8010');
      return '() => null$named';
    }

    void onTriggers(t.DeferredBlockTriggers triggers, bool prefetch) {
      String m(String name) => prefetch ? 'prefetch${name[0].toUpperCase()}${name.substring(1)}' : name;
      final idle = triggers.idle;
      if (idle != null) create.line('$c.${m('onIdle')}(${idle.timeout == null ? '' : idle.timeout!.round()});');
      if (triggers.immediate != null) create.line('$c.${m('onImmediate')}();');
      final timer = triggers.timer;
      if (timer != null) create.line('$c.${m('onTimer')}(${timer.delay.round()});');
      final hover = triggers.hover;
      if (hover != null) create.line('$c.${m('onHover')}(${target(hover)});');
      final interaction = triggers.interaction;
      if (interaction != null) create.line('$c.${m('onInteraction')}(${target(interaction)});');
      final viewport = triggers.viewport;
      if (viewport != null) {
        final options = viewport.options;
        final o = options == null ? '' : ', options: ${value(options, inj)}';
        create.line('$c.${m('onViewport')}(${target(viewport)}$o);');
      }
    }

    // `hydrate` triggers (incremental hydration) come first (Angular's
    // ingestion order: hydrate, regular, prefetch).
    final hydrate = n.hydrateTriggers;
    if (hydrate.never != null) create.line('$c.hydrateNever();');
    final hydrateIdle = hydrate.idle;
    if (hydrateIdle != null) {
      create.line('$c.hydrateOnIdle(${hydrateIdle.timeout == null ? '' : hydrateIdle.timeout!.round()});');
    }
    if (hydrate.immediate != null) create.line('$c.hydrateOnImmediate();');
    final hydrateTimer = hydrate.timer;
    if (hydrateTimer != null) create.line('$c.hydrateOnTimer(${hydrateTimer.delay.round()});');
    if (hydrate.hover != null) create.line('$c.hydrateOnHover();');
    if (hydrate.interaction != null) create.line('$c.hydrateOnInteraction();');
    final hydrateViewport = hydrate.viewport;
    if (hydrateViewport != null) {
      final options = hydrateViewport.options;
      create.line('$c.hydrateOnViewport(${options == null ? '' : value(options, inj)});');
    }
    final hydrateWhen = hydrate.when;
    if (hydrateWhen != null) update.line('$c.hydrateWhen(${value(hydrateWhen.value, inj)});');

    onTriggers(n.triggers, false);
    onTriggers(n.prefetchTriggers, true);
    final when = n.triggers.when;
    final prefetchWhen = n.prefetchTriggers.when;
    // Without a regular trigger, the block loads when the browser is idle.
    if (n.triggers.keys.isEmpty) create.line('$c.onIdle();');
    if (when != null) update.line('$c.when(${value(when.value, inj)});');
    if (prefetchWhen != null) update.line('$c.prefetchWhen(${value(prefetchWhen.value, inj)});');

    queryEntries.add(_QViews('$c.views',
        [main, if (loading != null) loading, if (placeholder != null) placeholder, if (error != null) error],
        register: c));
  }

  static String? _deferTriggerReference(t.DeferredTrigger trigger) => switch (trigger) {
        t.HoverDeferredTrigger(:final reference) => reference,
        t.InteractionDeferredTrigger(:final reference) => reference,
        t.ViewportDeferredTrigger(:final reference) => reference,
        _ => null,
      };

  /// The [BranchFactory] [name] declared by [_branchFactory] (instantiated
  /// with the type arguments of a generic component).
  String _branchFactoryRef(String name) => '$name${comp.typeArguments}';

  /// A static [BranchFactory] (no closure per container): [host] is
  /// always this view, the container's host.
  void _branchFactory(String name, List<_View> views) {
    for (final v in views) {
      v._branchFactoryView = true;
    }
    // Written once the views are built: static views (see [_View.isStatic])
    // have no class.
    lateMembers.add(() {
      final b = StringBuffer(
          "@pragma('dart2js:as:trust')\n  static ngx.View $name${comp.typeParameters}(ngx.View host, int branch) {\n");
      if (views.length == 1) {
        b.write('    return ${_newBranchView(views[0])};\n  }');
      } else {
        b.write('    switch (branch) {\n');
        for (var i = 0; i < views.length; i++) {
          b.write('      case $i:\n        return ${_newBranchView(views[i])};\n');
        }
        b.write("    }\n    throw StateError('unknown branch \$branch');\n  }");
      }
      return b.toString();
    });
  }

  /// Creates [view] (a view of a branch of a container of this view) in a
  /// branch factory, whose `host` is this view.
  String _newBranchView(_View view) {
    if (!view.isStatic) return '${view.typeName}(host as $typeName)';
    final io = view.injectorOverride;
    return 'ngx.StaticEmbeddedView(host, ${view.className}${io == null ? '' : ', (host as $typeName).$io'})';
  }

  void _switchBlock(t.SwitchBlock n, _Parent parent, String inj) {
    final anchors = _branchAnchors(parent, [for (final g in n.groups) g.i18n]);
    final anchor = anchors?.first ?? _anchor(parent);
    final c = next('_c');
    final factory = next('_sw');
    fields.add('late final ngx.ConditionalContainer $c;');
    create.line('addContainer($c = ngx.ConditionalContainer(this, $anchor, ${_branchFactoryRef(factory)}'
        '${anchors == null ? '' : ', [${anchors.join(', ')}]'}));');
    final sv = next('sw');
    update.line('final $sv = ${value(n.expression, inj)};');
    final b = next('b');
    update.line('final int $b;');
    final views = <String>[];
    final viewObjects = <_View>[];
    var defaultIndex = -1;
    var first = true;
    // Like the `switch` of Angular's type-check block: a case is narrowed by
    // the expression being equal to one of its values and different from the
    // preceding ones, `@default` by it being different from all of them.
    final narrowing = ExpressionTranslator(scope(inj));
    final different = <String>{};
    final allDifferent = {
      for (final g in n.groups)
        for (final cs in g.cases)
          if (cs.expression case final value?) ...narrowing.whenDifferent(n.expression, value),
    };
    for (var i = 0; i < n.groups.length; i++) {
      final g = n.groups[i];
      final view = comp.newView(this, 'Case', _ViewKind.embedded);
      view._inheritInjector(inj);
      views.add(view.typeName);
      viewObjects.add(view);
      Set<String>? narrowed;
      for (final cs in g.cases) {
        final paths = switch (cs.expression) {
          null => allDifferent,
          final value => {...different, ...narrowing.whenEqual(n.expression, value)},
        };
        narrowed = narrowed?.intersection(paths) ?? paths;
        if (cs.expression case final value?) different.addAll(narrowing.whenDifferent(n.expression, value));
      }
      for (final key in narrowed ?? const <String>{}) {
        view.narrowings[key] = const _NonNullNarrowing();
      }
      final conds = <String>[];
      for (final cs in g.cases) {
        final expr = cs.expression;
        if (expr == null) {
          defaultIndex = i;
        } else {
          conds.add('$sv == ${value(expr, inj)}');
        }
      }
      if (conds.isNotEmpty) {
        update.block('${first ? '' : 'else '}if (${conds.join(' || ')})', () => update.line('$b = $i;'));
        first = false;
      }
      _i18nBuild(view, g.children, parent, g, g.i18n, anchors?[i]);
    }
    if (first) {
      update.line('$b = $defaultIndex;');
    } else {
      update.block('else', () => update.line('$b = $defaultIndex;'));
    }
    update.line('$c.branch($b);');
    _branchFactory(factory, viewObjects);
    queryEntries.add(_QViews('$c.views', viewObjects, register: c));
  }

  static const Map<String, String> _forContext = {
    r'$index': 'index',
    r'$count': 'count',
    r'$first': 'first',
    r'$last': 'last',
    r'$even': 'even',
    r'$odd': 'odd',
  };

  void _forBlock(t.ForLoopBlock n, _Parent parent, String inj) {
    final i18nAnchor = _i18nBlockAnchor(parent, n.i18n);
    final anchor = i18nAnchor ?? _anchor(parent);
    final cast = next('_forcast');
    late final String source;
    final sourceUses = comp.recordLocals(() => source = value(n.expression, inj));
    fields.add('late final $cast = ngx.caster(() => $source);');
    final c = next('_c');
    fields.add('late final ngx.RepeaterContainer<Object?> $c;');

    final view = comp.newView(this, 'For', _ViewKind.forItem);
    view._inheritInjector(inj);
    final item = 'v\$${n.item.name}';
    view.fields.add('late var $item = declaration.$cast(\$implicit);');
    view.implicitChanged.add('$item = declaration.$cast(\$implicit);');
    view.locals[n.item.name] = _Local(item, source: (ast: n.expression, view: this, isItem: true))
      ..uses.addAll(sourceUses);
    _forContext.forEach((k, v) => view.locals[k] = _Local(v));
    for (final v in n.contextVariables) {
      final mapped = _forContext[v.value];
      if (mapped != null) view.locals[v.name] = _Local(mapped);
    }

    // Track function: may read the item, $index (and its aliases) and the
    // component.
    final trackFn = _trackFunction(n, cast, inj);

    String emptyArgs = '';
    _View? emptyView;
    String? emptyContainer;
    final empty = n.empty;
    if (empty != null) {
      final i18nEmptyAnchor = _i18nBlockAnchor(parent, empty.i18n);
      final emptyAnchor = i18nEmptyAnchor ?? _anchor(parent is _BranchParent ? parent.branches[1] : parent);
      final ec = next('_ce');
      final ef = next('_empty');
      final ev = comp.newView(this, 'Empty', _ViewKind.embedded);
      ev._inheritInjector(inj);
      fields.add('late final ngx.ConditionalContainer $ec;');
      create.line('addContainer($ec = ngx.ConditionalContainer(this, $emptyAnchor, ${_branchFactoryRef(ef)}));');
      _branchFactory(ef, [ev]);
      emptyArgs = ', emptyContainer: $ec, createEmpty: ${_branchFactoryRef(ef)}';
      _i18nBuild(ev, empty.children, parent, empty, empty.i18n, i18nEmptyAnchor);
      emptyView = ev;
      emptyContainer = ec;
    }
    final itemFactory = next('_for');
    extraMembers.add("@pragma('dart2js:as:trust')\n  static ngx.ForView<ngx.View, Object?> "
        '$itemFactory${comp.typeParameters}(ngx.View host, Object? item, int i, int n) => '
        '${view.typeName}(host as $typeName, item, i, n);');
    create.line('addContainer($c = ngx.RepeaterContainer<Object?>(this, $anchor, $trackFn, '
        '${_branchFactoryRef(itemFactory)}$emptyArgs));');
    update.line('$c.update($source);');
    _i18nBuild(view, n.children, parent, n, n.i18n, i18nAnchor);
    queryEntries.add(_QViews('$c.views', [view], register: c));
    if (emptyView != null) queryEntries.add(_QViews('$emptyContainer.views', [emptyView], register: emptyContainer));
  }

  String _trackFunction(t.ForLoopBlock n, String cast, String inj) {
    final track = n.trackBy;
    if (track == null) return 'ngx.trackByItem';
    final ast = _unwrap(track);
    if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver) {
      if (ast.name == n.item.name) return 'ngx.trackByItem';
      if (ast.name == r'$index' || n.contextVariables.any((v) => v.name == ast.name && v.value == r'$index')) {
        return 'ngx.trackByIndex';
      }
    }
    final names = <String, String>{n.item.name: '$cast(\$\$item)', r'$index': r'$$i'};
    for (final v in n.contextVariables) {
      if (v.value == r'$index') names[v.name] = r'$$i';
    }
    final allowed = [
      n.item.name,
      for (final v in n.contextVariables)
        if (v.value == r'$index') v.name,
    ];
    final trackScope = _TrackScope(this, inj, names,
        forbidden: {
          for (final v in n.contextVariables)
            if (!allowed.contains(v.name)) v.name,
          ..._declaredNames(n.children),
        },
        allowed: allowed);
    final code = ExpressionTranslator(trackScope).value(track);
    return '(\$\$i, \$\$item) => $code';
  }

  void _let(t.LetDeclaration n, String inj) {
    final field = 'v\$${n.name}';
    late final String code;
    final uses = comp.recordLocals(() => code = value(n.value, inj));
    _lets[n]!.uses.addAll(uses);
    fields.add('late var $field = $code;');
    update.line('$field = $code;');
  }

  // ----- queries -------------------------------------------------------------

  /// Code reaching [q]'s `Query` field from this view.
  String queryPath(_QueryDef q) {
    final k = depth - q.owner.depth;
    return k == 0 ? q.field : '${List.filled(k, 'declaration').join('.')}.${q.field}';
  }

  /// Whether [q]'s results can include nodes of this view (or of views
  /// created in its containers).
  bool participates(_QueryDef q) => _participation[q.id] ??=
      // A view declared outside the query's owner (the view of a content
      // query's host, nested in this one) holds none of its results.
      q.owner.depth <= depth &&
          queryEntries.any((e) => switch (e) {
                _QMatch() => e.values.containsKey(q.id),
                _QViews() => e.views.any((v) => v.participates(q)),
              });

  /// Declares the component's view queries (component view only).
  void _declareViewQueries() {
    final cm = comp.meta;
    for (final qm in cm.viewQueries) {
      if (!_checkQueryMember(qm)) continue;
      final type = qm.isSignal ? 'Object?' : ViewGenerator.queryResultType(cm, qm);
      final q = comp.addQuery(qm, this, next('_vq'), type);
      comp.viewQueries.add(q);
      fields.add('late final ngx.Query<$type> ${q.field};');
      create.line(
          '${q.field} = ngx.Query<$type>(_qc${q.id}${qm.emitDistinctChangesOnly ? '' : ', emitDistinctChangesOnly: false'});');
      create.line('addCleanup(${q.field}.destroy);');
      final target = 'ctx.${qm.propertyName}';
      if (qm.isSignal) {
        create.line('ngx.bindQuerySignal($target, ${q.field}, this);');
      } else {
        final stmt = 'if (${q.field}.refresh()) ${ViewGenerator.queryAssign(cm, qm, target, '${q.field}.list')}';
        _viewQueryRefresh.add(_QueryRefresh(q, stmt, compat: cm.isCompat));
      }
    }
  }

  bool _checkQueryMember(QueryMeta qm) {
    if (!qm.propertyName.startsWith('_')) return true;
    comp.diagnostic(
        0,
        0,
        "Query '${qm.propertyName}' of ${comp.meta.name} must be a public member: "
        'ngx generates the code assigning it in a separate library',
        code: 'NGX0003');
    return false;
  }

  /// Queries that can match the node being generated, which has [directives].
  Iterable<_QueryDef> _activeQueries([Iterable<ScopeEntry<DirectiveMeta>> directives = const []]) sync* {
    yield* comp.viewQueries;
    for (final q in comp.activeContentQueries) {
      if (_inQueryScope(q, directives)) yield q;
    }
  }

  /// Whether the node being generated is in the content of [q]'s host (a
  /// direct child with `descendants: false`: only `<ng-container>`s and
  /// templates may come in between, as in Angular's `isApplyingToNode`).
  bool _inQueryScope(_QueryDef q, Iterable<ScopeEntry<DirectiveMeta>> directives) {
    final anc = comp.ancestors;
    var i = anc.length - 1;
    while (i >= 0 && anc[i].id != q.hostId) {
      i--;
    }
    if (i < 0) return false;
    if (q.directive!.meta.isCompat) {
      // ngcompiler (`CompileElement._getQueriesFor`): the parent of the nodes
      // of a template is the one of the template, whose directives do not
      // find them. Only the nodes with directives count, the one being
      // generated included.
      if (anc[i].isTemplate) return false;
      final own = directives.isEmpty ? 0 : 1;
      return q.meta.descendants || anc.skip(i + 1).where((a) => a.hasDirectives && !a.isTemplate).length + own <= 1;
    }
    if (q.meta.descendants) return true;
    for (var j = i + 1; j < anc.length; j++) {
      if (!anc[j].transparent) return false;
    }
    return true;
  }

  /// What [q] reads on [node] (Angular's `matchTNode` +
  /// `matchTNodeWithReadOption`): one entry per match, each `'elementRef'`,
  /// `'templateRef'`, `'viewContainerRef'` or a directive of the node.
  List<Object> _queryMatchKinds(_QueryDef q, t.Node node, Iterable<ScopeEntry<DirectiveMeta>> directives,
      {required bool isTemplate}) {
    final results = <Object>[];
    void add(ScopeEntry<DirectiveMeta>? value) {
      final read = q.readName;
      if (read == null) {
        results.add(value ?? (isTemplate ? 'templateRef' : 'elementRef'));
      } else if (read == 'ElementRef') {
        results.add('elementRef');
      } else if (read == 'ViewContainerRef') {
        results.add('viewContainerRef');
      } else if (read == 'TemplateRef') {
        if (isTemplate) results.add('templateRef');
      } else {
        for (final d in directives) {
          if (d.meta.name == read) {
            results.add(d);
            return;
          }
        }
        final provided = _providedToken(directives, q.meta.read!, unit: q.meta.unit);
        if (provided != null) results.add(provided);
      }
    }

    final names = q.refNames;
    if (names != null) {
      final refs = node is t.Element ? node.references : (node is t.Template ? node.references : const <t.Reference>[]);
      for (final name in names) {
        for (final r in refs) {
          if (r.name != name) continue;
          ScopeEntry<DirectiveMeta>? value;
          if (r.value.isNotEmpty) {
            for (final d in directives) {
              if (d.meta.exportAs.contains(r.value)) value = d;
            }
            if (value == null) break; // NG8003, reported for the reference
          } else {
            for (final d in directives) {
              if (d.meta.isComponent) value = d;
            }
          }
          add(value);
          break;
        }
        // Strings can be DI tokens too.
        final provided = _providedToken(directives, dartString(name), text: name);
        if (provided != null) {
          if (q.readName == null) {
            results.add(provided);
          } else {
            add(null);
          }
        }
      }
      return results;
    }
    final type = q.typeName;
    if (type == 'TemplateRef') {
      if (isTemplate) add(null);
      return results;
    }
    for (final d in directives) {
      if (d.meta.name == type) {
        add(d);
        return results;
      }
    }
    // A type predicate naming a token the node's directives provide
    // (Angular's `locateDirectiveOrProvider`: `@ViewChild(NgForm)` finds a
    // directive providing `NgForm`).
    if (type != null && q.meta.predicate is String) {
      final provided = _providedToken(directives, q.meta.predicate as String, unit: q.meta.unit);
      if (provided != null) {
        if (q.readName == null) {
          results.add(provided);
        } else {
          add(null);
        }
      }
    }
    return results;
  }

  static final RegExp _stringLiteral = RegExp('''^r?['"]''');

  /// The token with the source [token] (of [unit]), with the value [text] if
  /// it is a string, when one of [directives] provides it in its `providers`.
  _ProvidedToken? _providedToken(Iterable<ScopeEntry<DirectiveMeta>> directives, String token,
      {LibraryNode? unit, String? text}) {
    if (text == null && _stringLiteral.hasMatch(token)) text = decodeDartStringLiteral(token, 0, token.length).value;
    final name = _QueryDef.simpleTypeName(token);
    for (final d in directives) {
      final providers = d.meta.providersExpr;
      if (providers == null) continue;
      final multi = _providesToken(d.meta.sourceUnit, providers, name, text, {});
      if (multi != null) {
        return _ProvidedToken(unit == null ? token : comp.scope.sourceText(unit, token), multi: multi);
      }
    }
    return null;
  }

  /// Whether the `providers:` expression [e] of [lib] provides the token
  /// named [name], or the string [text]: with a provider of it, the bare
  /// class, or through a constant list. Returns whether it is a multi
  /// provider, or null when the token is not provided.
  bool? _providesToken(LibraryNode lib, ConstExpr e, String name, String? text, Set<String> visited) {
    bool isToken(ConstExpr t) => text != null
        ? t is StringLiteral && t.value == text
        : (t is Identifier && t.name == name) || (t is PropertyAccess && t.name == name && t.target is Identifier);
    switch (e) {
      case ListLiteral(:final elements):
        for (final el in elements) {
          final multi = _providesToken(lib, el, name, text, visited);
          if (multi != null) return multi;
        }
        return null;
      case SpreadElement(:final expression):
        return _providesToken(lib, expression, name, text, visited);
      case Instantiation(:final typeName, :final arguments):
        if (!typeName.endsWith('Provider') && typeName != 'provide') return null;
        if (arguments.positional.isEmpty || !isToken(arguments.positional.first)) return null;
        return switch (arguments.named['multi']) { BoolLiteral(value: true) => true, _ => false };
      case _ when isToken(e):
        return false;
      case Identifier(name: final variable, :final prefix):
        return _listProvidesToken(lib, variable, prefix, name, text, visited);
      case PropertyAccess(target: Identifier(name: final prefix, prefix: null), name: final variable):
        return _listProvidesToken(lib, variable, prefix, name, text, visited);
      default:
        return null;
    }
  }

  bool? _listProvidesToken(
      LibraryNode lib, String variable, String? prefix, String name, String? text, Set<String> visited) {
    final Declaration? decl;
    try {
      decl = comp.gen.program.resolve(lib, variable, prefix: prefix);
    } on ProgramError {
      return null;
    }
    if (decl == null || decl.kind != DeclarationKind.variable) return null;
    if (!visited.add('${decl.library.uri}#$variable')) return null;
    for (final unit in [decl.library, ...comp.gen.program.partsOf(decl.library)]) {
      for (final v in unit.info.variables) {
        final init = v.initializerExpression;
        if (v.name == variable && init != null) return _providesToken(unit, init, name, text, visited);
      }
    }
    return null;
  }

  /// A field holding the native node [native] (a local of createView).
  String _queryNative(String native) => _queryNatives[native] ??= () {
        final f = next('_qn');
        fields.add('late final Object $f;');
        create.line('$f = $native;');
        return f;
      }();

  static final RegExp _elementRefType = RegExp(r'^(?:[A-Za-z_$][\w$]*\.)?ElementRef\s*<(.*)>$');

  String _queryValueCode(_QueryDef q, Object kind, _Host host,
      {required String native, required String inj, String? tplRef}) {
    if (kind is ScopeEntry<DirectiveMeta>) return host.instanceOf(kind);
    // A multi provider contributes each of its values.
    if (kind is _ProvidedToken) {
      final value = '${host.injector ?? inj}.get<Object?>(${kind.token})';
      return kind.multi ? '...$value as List<Object?>' : value;
    }
    switch (kind) {
      case 'templateRef':
        return tplRef!;
      case 'viewContainerRef':
        final i = host.injector;
        if (i != null) return '$i.get<ngx.ViewContainerRef>(ngx.ViewContainerRef)';
        final f = next('_qv');
        fields.add('late final ngx.ViewContainerRef $f = '
            'ngx.NodeInjector($inj, ${_queryNative(native)}, renderer: renderer, view: this)'
            '.get<ngx.ViewContainerRef>(ngx.ViewContainerRef);');
        return f;
      default:
        // A decorator query typed `ElementRef<X>` gets an `ElementRef<X>`.
        // AngularDart: a query typed as a DOM element (`dart:html` or
        // `package:web`) gets the element (ngcompiler `QueryValues`).
        final declaring = q.directive?.meta ?? comp.meta;
        if (declaring.isCompat && isDomElementType(comp.gen.program, declaring.sourceUnit, q.type.trim())) {
          return '(${_queryNative(native)} as dynamic)';
        }
        final arg = _elementRefType.firstMatch(q.type.trim())?.group(1)?.trim();
        if (arg != null && arg != 'Object') return 'ngx.ElementRef<$arg>(${_queryNative(native)} as $arg)';
        return 'ngx.ElementRef<Object>(${_queryNative(native)})';
    }
  }

  /// Records the query matches of [node], declares the content queries of
  /// its directives and enters it. Returns the queries to close with
  /// [_leaveQueryNode] after its content.
  List<_QueryDef> _enterQueryNode(t.Node node, _Host host,
      {required String native, required String inj, String? tplRef, required bool transparent}) {
    final values = <int, List<String>>{};
    void match(_QueryDef q) {
      final kinds = _queryMatchKinds(q, node, host.all, isTemplate: node is t.Template);
      if (kinds.isEmpty) return;
      values[q.id] = [for (final k in kinds) _queryValueCode(q, k, host, native: native, inj: inj, tplRef: tplRef)];
    }

    _activeQueries(host.all).forEach(match);
    final id = comp.nextHostId();
    final declared = <_QueryDef>[];
    for (final d in host.all) {
      final cqs = d.meta.contentQueries;
      for (var i = 0; i < cqs.length; i++) {
        final qm = cqs[i];
        if (qm.propertyName.startsWith('_')) continue; // NGX0003, reported with the directive
        final type = qm.isSignal ? 'Object?' : ViewGenerator.queryResultType(d.meta, qm);
        final q = comp.addQuery(qm, this, next('_cq'), type, hostId: id, directive: d);
        final inst = host.instanceOf(d);
        fields.add('late final ngx.Query<Object?> ${q.field};');
        create.line('${q.field} = ${d.defRef}.createContentQuery!($i, $inst, _qc${q.id}, this);');
        create.line('addCleanup(${q.field}.destroy);');
        if (!qm.isSignal) {
          final stmt = '${d.defRef}.refreshContentQuery!($i, $inst, ${q.field});';
          _contentQueryRefresh.add(_QueryRefresh(q, stmt, compat: d.meta.isCompat));
        }
        declared.add(q);
        // AngularDart: the content queries of a directive select its own
        // element too.
        if (d.meta.isCompat) match(q);
      }
    }
    if (values.isNotEmpty) queryEntries.add(_QMatch(values));
    comp.activeContentQueries.addAll(declared);
    comp.ancestors.add(_Ancestor(id, transparent: transparent, hasDirectives: host.all.isNotEmpty, isTemplate: node is t.Template));
    return declared;
  }

  void _leaveQueryNode(List<_QueryDef> declared) {
    comp.ancestors.removeLast();
    for (final q in declared) {
      comp.activeContentQueries.remove(q);
    }
  }

  void _emitQueries(CodeWriter out) {
    for (final q in comp.queries) {
      final owns = identical(q.owner, this);
      if (!owns && !participates(q)) continue;
      out.block('void _qc${q.id}(List<Object?> out)', () {
        for (final e in queryEntries) {
          switch (e) {
            case _QMatch():
              for (final v in e.values[q.id] ?? const <String>[]) {
                out.line(v.startsWith('...') ? 'out.addAll(${v.substring(3)});' : 'out.add($v);');
              }
            case _QViews():
              final vs = [
                for (final v in e.views)
                  if (v.participates(q)) v
              ];
              if (vs.isEmpty) continue;
              out.block('for (final v in ${e.loop})', () {
                for (var i = 0; i < vs.length; i++) {
                  out.line('${i == 0 ? 'if' : 'else if'} (v is ${vs[i].typeName}) v._qc${q.id}(out);');
                }
              });
          }
        }
      });
    }
    final contentRefresh = _queryRefresh(_contentQueryRefresh, static: false).toList();
    if (contentRefresh.isNotEmpty) {
      out.line('@override');
      out.block('void refreshContentQueries()', () {
        for (final l in contentRefresh) {
          out.line(l);
        }
      });
    }
    final viewRefresh = _queryRefresh(_viewQueryRefresh, static: false).toList();
    if (viewRefresh.isNotEmpty) {
      out.line('@override');
      out.block('void refreshViewQueries()', () {
        for (final l in viewRefresh) {
          out.line(l);
        }
      });
    }
  }

  /// End of the creation pass: register the queries of containers and
  /// templates, mark this view's queries dirty (Angular's
  /// `finishViewCreation`) and resolve static queries.
  void _emitQueryCreationEpilogue(CodeWriter out) {
    for (final e in queryEntries) {
      if (e is! _QViews || e.register == null) continue;
      final qs = [
        for (final q in comp.queries)
          if (q.owner.depth <= depth && e.views.any((v) => v.participates(q))) queryPath(q),
      ];
      if (qs.isNotEmpty) out.line('${e.register}.queries = [${qs.join(', ')}];');
    }
    for (final q in comp.queries) {
      if (participates(q)) out.line('${queryPath(q)}.setDirty();');
    }
    for (final l in _queryRefresh(_contentQueryRefresh, static: true)) {
      out.line(l);
    }
    for (final l in _queryRefresh(_viewQueryRefresh, static: true)) {
      out.line(l);
    }
  }

  // ----- emission ------------------------------------------------------------

  void emit(CodeWriter out) {
    // AngularDart: ngdart's crash detection (see
    // lib/src/compat/core/crash_detection.dart).
    final mixins = comp.meta.isCompat && kind != _ViewKind.boundaryError ? ' with ngxc.ViewCrashDetection' : '';
    out.block('final class $className${comp.typeParameters} extends $baseClass$mixins', () {
      out.line(constructor);
      out.blank();
      if (kind == _ViewKind.component && comp.typeArguments.isNotEmpty) {
        // The view exists before the instance (see ComponentRef.create): the
        // typed instance is read once, on first use.
        out.line('@override');
        out.line('late final ${comp.ctxType} ctx = ref.instance as ${comp.ctxType};');
      }
      if (kind != _ViewKind.component) {
        out.line('${comp.ctxType} get ctx => declaration.ctx;');
        final io = injectorOverride;
        if (io != null) {
          out.line('@override');
          out.line('ngx.Injector get declarationInjector => declaration.$io;');
        }
      }
      for (final f in fields) {
        out.line(f);
      }
      for (final m in extraMembers) {
        out.line(m);
      }
      for (final m in lateMembers) {
        out.line(m());
      }
      _emitQueries(out);
      if (implicitChanged.isNotEmpty) {
        out.line('@override');
        out.block('void implicitChanged()', () {
          for (final l in implicitChanged) {
            out.line(l);
          }
        });
      }
      out.blank();
      out.line('@override');
      out.block('void createView()', () {
        out.line('final r = renderer;');
        // Template nodes are created and attached through the node renderer:
        // the hydration runtime's while the view claims server-rendered nodes.
        out.line('final nr = nodeRenderer;');
        if (kind == _ViewKind.component) out.line('final host = hostElement;');
        out.raw(_indent(_createBody, '    '));
        if (_compatDestroyOrder.isNotEmpty) out.line('_ngxCreated = true;');
      });
      if (_compatDestroyOrder.isNotEmpty) _emitCompatDestroy(out);
      final updateCode = update.toString();
      if (updateCode.trim().isNotEmpty || updatePrologue.isNotEmpty) {
        out.blank();
        out.line('@override');
        out.block('void updateView()', () {
          out.line('final r = renderer;');
          out.line('final ctx = this.ctx;');
          for (final l in updatePrologue) {
            out.line(l);
          }
          out.raw(_indent(updateCode, '    '));
        });
      }
    });
  }

  /// AngularDart views: destroys in ngcompiler's order
  /// (`_generateDestroyMethod`): the views of the containers, the views of the child components, then the
  /// `ngOnDestroy` of the directives and components, the descendants of an
  /// element before it. A view whose creation did not complete is destroyed
  /// in the default order.
  void _emitCompatDestroy(CodeWriter out) {
    out.line('bool _ngxCreated = false;');
    out.blank();
    out.line('@override');
    out.block('void destroyComponentsAndDirectives()', () {
      out.block('if (_ngxCreated)', () {
        out.line('destroyContainers();');
        for (final c in _compatDestroyedViews) {
          out.line('$c.componentView.destroyInternal();');
        }
        for (final f in _compatDestroyOrder) {
          out.line('$f.destroy();');
        }
      });
      out.line('super.destroyComponentsAndDirectives();');
    });
  }

  static String _indent(String code, String prefix) {
    if (code.isEmpty) return '';
    final b = StringBuffer();
    for (final line in code.split('\n')) {
      if (line.isEmpty) continue;
      b
        ..write(prefix)
        ..writeln(line);
    }
    return b.toString();
  }
}

/// Directives and component instantiated on one node.
/// What the template or the `host` of a directive binds of the classes and
/// styles of an element.
class _StylingSource {
  _StylingSource({this.hasStaticClass = false, this.hasStaticStyle = false});

  factory _StylingSource.ofHost(HostMeta host) {
    final source = _StylingSource(
        hasStaticClass: host.attributes.containsKey('class'), hasStaticStyle: host.attributes.containsKey('style'));
    for (final name in host.properties.keys) {
      if (name == 'class') {
        source.classMap = true;
      } else if (name == 'style') {
        source.styleMap = true;
      } else if (name.startsWith('class.')) {
        source.classes.add(name.substring(6));
      } else if (name.startsWith('style.')) {
        // `style.width.px`; custom properties may have dots.
        final style = name.substring(6);
        final dot = style.startsWith('--') ? -1 : style.indexOf('.');
        source.styles.add(dot < 0 ? style : style.substring(0, dot));
      }
    }
    return source;
  }

  final bool hasStaticClass, hasStaticStyle;
  bool classMap = false, styleMap = false;
  final Set<String> classes = {}, styles = {};

  /// Whether two of [sources] may bind the same class or style. A static
  /// value is only in the way of a map, which gives it back.
  static bool collide(List<_StylingSource> sources) =>
      _collide([for (final s in sources) (s.classMap, s.hasStaticClass, s.classes)]) ||
      _collide([for (final s in sources) (s.styleMap, s.hasStaticStyle, s.styles)]);

  static bool _collide(List<(bool map, bool fixed, Set<String> names)> sources) {
    for (final (i, a) in sources.indexed) {
      for (final (j, b) in sources.indexed) {
        if (i == j) continue;
        if (a.$1 && (b.$1 || b.$2 || b.$3.isNotEmpty)) return true;
        if (a.$3.any(b.$3.contains)) return true;
      }
    }
    return false;
  }
}

class _Host {
  _Host(this.component, this.directives, [this.componentHostDirectives = const [], this.beforeComponent = 0]);
  final ScopeEntry<DirectiveMeta>? component;

  /// The directives, each group of host directives before the directives
  /// matching the node.
  final List<ScopeEntry<DirectiveMeta>> directives;

  /// How many of the first [directives] come before [component]
  /// (AngularDart, see [_Component.directivesBefore]).
  final int beforeComponent;

  /// The host directives of [component], applied before it.
  final List<ScopeEntry<DirectiveMeta>> componentHostDirectives;
  String? componentField;

  /// Field of the `ElementStyling` of the element, if it needs one.
  String? styling;

  /// Code of the node injector (null when the node has none).
  String? injector;

  /// Directive → (instance field, DirectiveRef field).
  final Map<ScopeEntry<DirectiveMeta>, (String, String?)> directiveFields = {};

  /// Generic directives (and component) of the node whose type arguments
  /// are inferred.
  final Map<ScopeEntry<DirectiveMeta>, _TypeCtorSite> typeCtorSites = {};

  /// Field holding the component instance with its inferred type (generic
  /// components with a type constructor site).
  String? typedComponentField;

  /// The order in which inputs are written and outputs listened to: host
  /// directives first (Angular's `setAllInputsForProperty`).
  late final List<ScopeEntry<DirectiveMeta>> all = [
    ...componentHostDirectives,
    for (final d in directives)
      if (d.isHostDirective) d,
    for (final d in directives.take(beforeComponent)) d,
    if (component != null) component!,
    for (final d in directives.skip(beforeComponent))
      if (!d.isHostDirective) d,
  ];

  /// The host directives of the node applied by [d], a directive matching it.
  List<ScopeEntry<DirectiveMeta>> hostDirectivesOf(ScopeEntry<DirectiveMeta> d) {
    if (identical(d, component)) return componentHostDirectives;
    final uses = {for (final h in d.hostDirectives) h.use.meta.classInfo};
    return [
      for (final h in directives)
        if (h.isHostDirective && uses.contains(h.meta.classInfo)) h,
    ];
  }

  Iterable<ScopeEntry<DirectiveMeta>> get inApplicationOrder =>
      [...componentHostDirectives, if (component != null) component!, ...directives];

  String instanceOf(ScopeEntry<DirectiveMeta> d) =>
      identical(d, component) ? typedComponentField ?? '$componentField.instance' : directiveFields[d]!.$1;
}

// ---------------------------------------------------------------------------
// Queries (matched at compile time; runtime in core/view/query.dart)
// ---------------------------------------------------------------------------

/// One query of the template: a view query of the component, or a content
/// query of one directive instance.
/// A query match on a token provided by a directive of the node.
final class _ProvidedToken {
  const _ProvidedToken(this.token, {required this.multi});

  final bool multi;

  /// Source of the token (the query's type predicate), in the scope of the
  /// generated library.
  final String token;
}

/// The refresh statement of a query (see `_View._isStaticQuery`).
class _QueryRefresh {
  _QueryRefresh(this.query, this.statement, {required this.compat});
  final _QueryDef query;
  final String statement;

  /// Declared by an AngularDart directive or component.
  final bool compat;
}

class _QueryDef {
  _QueryDef(this.id, this.meta, this.owner, this.field, this.type, {this.hostId, this.directive});
  final int id;
  final QueryMeta meta;

  /// View declaring the `Query` field.
  final _View owner;
  final String field;
  final String type;

  /// Host node of a content query (null for view queries).
  final int? hostId;
  final ScopeEntry<DirectiveMeta>? directive;
  bool get isView => hostId == null;

  late final List<String>? refNames = meta.predicate is List
      ? [
          for (final s in meta.predicate as List)
            for (final part in (s as String).split(','))
              if (part.trim().isNotEmpty) part.trim(),
        ]
      : null;
  late final String? typeName = meta.predicate is String ? simpleTypeName(meta.predicate as String) : null;
  late final String? readName = meta.read == null ? null : simpleTypeName(meta.read!);

  /// `p.Foo<Bar>?` → `Foo`.
  static String simpleTypeName(String src) {
    var s = src.trim();
    final lt = s.indexOf('<');
    if (lt >= 0) s = s.substring(0, lt);
    final dot = s.lastIndexOf('.');
    if (dot >= 0) s = s.substring(dot + 1);
    if (s.endsWith('?')) s = s.substring(0, s.length - 1);
    return s.trim();
  }
}

/// A host node enclosing the node being generated.
class _Ancestor {
  const _Ancestor(this.id, {required this.transparent, required this.hasDirectives, required this.isTemplate});
  final int id;
  final bool hasDirectives;
  final bool isTemplate;

  /// `<ng-container>`s and templates do not count as parents for
  /// `descendants: false` content queries.
  final bool transparent;
}

sealed class _QEntry {}

/// Values a node contributes to queries (query id → value codes).
final class _QMatch extends _QEntry {
  _QMatch(this.values);
  final Map<int, List<String>> values;
}

/// Embedded views (of the given classes) iterated by [loop], whose
/// container or template [register] gets the participating queries.
final class _QViews extends _QEntry {
  _QViews(this.loop, this.views, {this.register});
  final String loop;
  final List<_View> views;
  final String? register;
}

// ---------------------------------------------------------------------------
// Expression scopes
// ---------------------------------------------------------------------------

class _Scope implements ExpressionScope, LocalAccessChecks, TypeChecks {
  _Scope(this.view, this.injector, this.eventVar, [this.eventClass]);

  final _View view;

  /// Injector code at the expression's location (for pipes).
  final String injector;

  @override
  final String? eventVar;

  /// The `package:web` class of `$event`, if it is read as one.
  final String? eventClass;

  @override
  String? get eventReceiver {
    if (eventClass == null) return eventVar == compatDomEvent ? _dynamicDomEvent : eventVar;
    view.comp.usesWebTypes = true;
    return '(\$event.native as ngxw.$eventClass)';
  }

  @override
  String get contextExpr => 'ctx';

  @override
  String? resolveLocal(String name) => view.resolve(name);

  /// Port of `isValidLetDeclarationAccess`: the bindings of a view run in
  /// order, while its listeners and child views run after them.
  @override
  void checkLocalRead(e.PropertyRead read) {
    if (eventVar != null) return;
    final let = view.locals[read.name]?.let;
    if (let == null || read.sourceSpan.start > let.sourceSpan.end.offset) return;
    view.comp.diagnostic(read.sourceSpan.start, read.sourceSpan.end,
        "Cannot read @let declaration '${read.name}' before it has been defined.",
        code: 'NG8016');
  }

  @override
  void illegalLocalWrite(e.PropertyRead target) {
    final name = target.name;
    final local = view.lookup(name)?.local;
    if (local == null || local.isReference || angularDart) {
      error('Cannot assign a value to template variable "$name". Template variables are read-only.', target);
    } else if (local.let != null) {
      view.comp.diagnostic(
          target.sourceSpan.start, target.sourceSpan.end, "Cannot assign to @let declaration '$name'.",
          code: 'NG8015');
    } else {
      view.comp.diagnostic(
          target.sourceSpan.start,
          target.sourceSpan.end,
          "Cannot use variable '$name' as the left-hand side of an assignment expression. Template variables are "
          'read-only.',
          code: 'NG8005');
    }
  }

  @override
  bool get angularDart => view.comp.meta.isCompat;

  @override
  String? methodTearOff(String name) {
    final meta = view.comp.meta;
    if (!(view.comp.gen.memberTypes.memberOf(meta.sourceUnit, meta.classInfo, name)?.isMethod ?? false)) return null;
    return view.tearOffs.putIfAbsent(name, () {
      final f = view.next('_to');
      view.fields.add('late final $f = ctx.$name;');
      return f;
    });
  }

  @override
  String? resolveExport(String name) => view.comp.exports.contains(name) ? name : null;

  @override
  String? staticMember(String name) => _compatStaticMember(view.comp.meta, name);

  @override
  void privateMember(e.ASTWithName ast, String name) => view.comp.diagnostic(
      ast.nameSpan.start, ast.nameSpan.end, privateMemberMessage(name, 'the template of ${view.comp.meta.name}'),
      code: 'NGX0003');

  @override
  void checkMember(e.ASTWithName ast, String name, {required bool isRoot}) =>
      view.checkMember(ast, name, isRoot: isRoot);

  @override
  late final bool narrows = view.hasNarrowings;

  @override
  String? localKey(String name) {
    final found = view.lookup(name);
    return found == null ? null : '${found.owner.className}#$name';
  }

  @override
  String? narrow(String key, String code) => view.narrowingOf(key)?.apply(code, view);

  @override
  String? memberType(String name) => ViewGenerator.memberType(view.comp.meta, name);

  @override
  String pipe(String name, String valueCode, List<String> argCodes, e.AST ast) {
    final entry = view.comp.scope.pipes[name];
    if (entry == null) {
      view.comp
          .diagnostic(ast.sourceSpan.start, ast.sourceSpan.end, "No pipe found with name '$name'.", code: 'NG8004');
      return 'null';
    }
    view.comp._used.add(entry.meta);
    final instance = 'ngx.instantiatePipe(${entry.defRef}, $injector, this)';
    final args = [valueCode, ...argCodes];
    final n = args.length;
    if (angularDart && entry.meta.pure && n <= 4) {
      // ngcompiler: the expressions of a component share its pure pipes, which
      // belong to the component view.
      final comp = view.comp;
      final shared = comp.sharedPipes.putIfAbsent(name, () {
        final p = comp.rootView.next('_sp');
        comp.rootView.fields.add('late final $p = ngx.instantiatePipe(${entry.defRef}, injector, this);');
        return p;
      });
      final pf = view.next('_pp');
      view.fields.add("late final $pf = ngx.Pure$n(${'declaration.' * view.depth}$shared.transform);");
      return '$pf.call(${args.join(', ')})';
    }
    if (entry.meta.pure && n <= 4) {
      // The pipe is created with its memoizing wrapper, on first use.
      final pf = view.next('_pp');
      view.fields.add('late final $pf = ngx.Pure$n($instance.transform);');
      return '$pf.call(${args.join(', ')})';
    }
    final p = view.next('_p');
    view.fields.add('late final $p = $instance;');
    if (!entry.meta.pure) return '$p.transform(${args.join(', ')})';
    final slot = view.next('_pp');
    view.fields.add('final $slot = ngx.PureSlot();');
    final params = [for (var i = 0; i < n; i++) 'ngx.typedValue(a[$i])'];
    return 'ngx.pureFunctionV($slot, [${args.join(', ')}], (a) => $p.transform(${params.join(', ')}))';
  }

  // AngularDart's literals are constants.
  @override
  String constantLiteral(String code) => angularDart ? 'const $code' : pureFunction(const [], (_) => code);

  @override
  String pureFunction(List<String> argCodes, String Function(List<String> params) build) {
    final slot = view.next('_pf');
    view.fields.add('final $slot = ngx.PureSlot();');
    final n = argCodes.length;
    if (n == 0) return 'ngx.pureFunction0($slot, () => ${build(const [])})';
    if (n <= 4) {
      final params = [for (var i = 0; i < n; i++) 'a$i'];
      return 'ngx.pureFunction$n($slot, ${argCodes.join(', ')}, (${params.join(', ')}) => ${build(params)})';
    }
    final params = [for (var i = 0; i < n; i++) 'a[$i]'];
    return 'ngx.pureFunctionV($slot, [${argCodes.join(', ')}], (a) => ${build(params)})';
  }

  @override
  void error(String message, e.AST ast) =>
      view.comp.diagnostic(ast.sourceSpan.start, ast.sourceSpan.end, message, code: 'NG8000');

  @override
  String withSourceSpan(String code, int start, int end) => view.comp.spanned(code, start, end);
}

/// Scope of a `@for` track expression: only the item, `$index` (and its
/// aliases) and component members are visible (Angular's restriction).
class _TrackScope extends _Scope {
  _TrackScope(_View view, String injector, this.names, {required this.forbidden, required this.allowed})
      : super(view, injector, null);

  /// Code of the variables the expression can read.
  final Map<String, String> names;

  /// The other names the loop's view declares.
  final Set<String> forbidden;

  /// The variables the error message names.
  final List<String> allowed;

  @override
  String? resolveLocal(String name) => names[name];

  @override
  void checkLocalRead(e.PropertyRead read) {
    final name = read.name;
    if (names.containsKey(name) || (!forbidden.contains(name) && view.resolve(name) == null)) return;
    view.comp.diagnostic(
        read.sourceSpan.start,
        read.sourceSpan.end,
        "Cannot access '$name' inside of a track expression. Only ${allowed.map((n) => "'$n'").join(', ')} and "
        'properties on the containing component are available to this expression.',
        code: 'NG8009');
  }

  @override
  String pureFunction(List<String> argCodes, String Function(List<String> params) build) => build(argCodes);

  // The variables of the loop are not locals of [view]: only the members of
  // the component are checked.
  @override
  void checkMember(e.ASTWithName ast, String name, {required bool isRoot}) {
    if (isRoot && !forbidden.contains(name) && view.resolve(name) == null) super.checkMember(ast, name, isRoot: true);
  }
}

// ---------------------------------------------------------------------------
// Host bindings
// ---------------------------------------------------------------------------

/// The attribute that the AngularDart binding `[attr.name.if]` adds when its
/// value is true, or null for the binding of a value.
String? conditionalAttribute(String name) => name.endsWith('.if') ? name.substring(0, name.length - 3) : null;

/// The static member [name] of the AngularDart class of [meta], if any.
String? _compatStaticMember(DirectiveMeta meta, String name) {
  if (!meta.isCompat) return null;
  final info = meta.classInfo;
  final isStatic = info.fields.any((f) => f.name == name && f.isStatic) ||
      info.methods.any((m) => m.name == name && m.isStatic && m.kind != DartMethodKind.setter);
  return isStatic ? '${meta.name}.$name' : null;
}

class _HostBindingsCompiler {
  _HostBindingsCompiler(this.gen, this.meta, this.diagnostics);

  final ViewGenerator gen;
  final DirectiveMeta meta;
  final List<NgxDiagnostic> diagnostics;

  late final CertainTypes certainTypes = CertainTypes(gen.program);

  /// Whether the generated code names `package:web` types (`ngxw.`).
  bool usesWebTypes = false;

  /// The binding being compiled: its expression and where it is declared.
  /// Null for one of a superclass of another library, whose changes may not
  /// compile this library again.
  (String, HostSource)? _current;
  TemplateSourceMap? _currentMap;

  void _enter(String expression, HostSource? source) {
    _current = null;
    _currentMap = null;
    if (source == null || !identical(source.unit.partOwner ?? source.unit, meta.library.partOwner ?? meta.library)) {
      return;
    }
    _current = (expression, source);
    final text = source.unit.source;
    if (source.start == source.keyStart || !_stringLiteral.hasMatch(text.substring(source.start, source.end))) return;
    final decoded = decodeDartStringLiteral(text, source.start, source.end);
    if (decoded.value == expression) _currentMap = decoded.map;
  }

  static final RegExp _stringLiteral = RegExp(r'^r?[' "'" r'"]');

  /// The range in the source of the range [start, end) of the expression of
  /// the current binding: the whole expression when it is not written in
  /// place.
  (int, int) _range(HostSource source, int start, int end) => switch (_currentMap) {
        final map? when end > start => (map.toFile(start), map.toFileEnd(end)),
        _ => (source.start, source.end),
      };

  /// Reports [message] at the range [start, end) of the current expression,
  /// or at the name of the binding.
  void _error(String message, {String code = 'NG8000', int start = 0, int end = 0, bool atName = false}) {
    final (unit, s, e) = switch (_current) {
      (_, final source) when atName => (source.unit, source.keyStart, source.keyEnd),
      (final expression, final source) => switch (_range(source, start, end > start ? end : expression.length)) {
          (final s, final e) => (source.unit, s, e),
        },
      null => (meta.sourceUnit, meta.classInfo.offset, meta.classInfo.nameOffset + meta.name.length),
    };
    diagnostics.add(NgxDiagnostic(unit, s, e, '${meta.name} host: $message', code: code));
  }

  /// [code] annotated with the range [start, end) of the current expression
  /// (see [_Component.spanned]).
  String spanned(String code, int start, int end) {
    final recorder = gen.sourceSpans;
    final current = _current;
    if (recorder == null || current == null || end <= start || code.isEmpty) return code;
    final (s, e) = _range(current.$2, start, end);
    return recorder.wrap(code, SourceSpanTarget(current.$2.unit.path, s, e, current.$2.unit.source));
  }

  /// The elements the directive can match, from its selector (port of
  /// `createHostElement`).
  late final List<String> _hostTagNames = () {
    final names = [
      for (final s in CssSelector.parse(meta.selector ?? '', angularDart: meta.isCompat))
        if (s.element case final element? when element != '*') element,
    ];
    return names.isEmpty ? [meta.isComponent ? 'ng-component' : 'ng-directive'] : names;
  }();

  /// Port of `checkHostElementProperty`.
  void _checkProperty(String name) {
    if (meta.isCompat) return;
    final schemas = switch (meta) { final ComponentMeta m => m.schemas, _ => const <SchemaMetadata>[] };
    for (final tagName in _hostTagNames) {
      if (gen._registry.hasProperty(tagName, name, schemas)) continue;
      _error("Can't bind to '$name' since it isn't a known property of '$tagName'.", code: 'NG8002', atName: true);
      return;
    }
  }

  String compile(CodeWriter out) {
    final name = '_${meta.name}\$HostBindings';
    final host = meta.host;
    final parser = makeBindingParser(namedArguments: meta.isCompat);
    // Parses the bindings one by one: the spans are relative to the text of
    // each expression.
    List<(T, String, HostSource?)> parse<T>(Map<String, String> bindings, Map<String, HostSource> sources,
        List<T>? Function(Map<String, String> binding, ParseSourceSpan span) parse) {
      final out = <(T, String, HostSource?)>[];
      bindings.forEach((name, expression) {
        _enter(expression, sources[name]);
        final loc = ParseLocation(ParseSourceFile(expression, '${meta.library.uri}#${meta.name}'), 0, 0, 0);
        final errors = parser.errors.length;
        for (final parsed in parse({name: expression}, ParseSourceSpan(loc, loc)) ?? <T>[]) {
          out.add((parsed, expression, sources[name]));
        }
        for (final err in parser.errors.skip(errors)) {
          _error(err.msg, start: err.span.start.offset, end: err.span.end.offset);
        }
      });
      return out;
    }

    final boundProps = parse(host.properties, host.propertySources, parser.createBoundHostProperties);
    final props = [for (final (p, _, _) in boundProps) p];
    final events = parse(host.listeners, host.listenerSources, parser.createDirectiveHostEventAsts);
    _current = null;
    final scope = _HostScope(this);
    final create = CodeWriter();
    final update = CodeWriter();
    final fields = <String>[];
    var n = 0;
    String? animateKind(String name) {
      if (name == 'animate.enter') return 'Enter';
      if (name == 'animate.leave') return 'Leave';
      _error("can't bind to '$name': only 'animate.enter' and 'animate.leave' are supported", atName: true);
      return null;
    }

    // Static host attributes; classes and styles merge with the element's
    // (Angular's host attribute merging).
    host.attributes.forEach((attr, value) {
      if (attr == 'class') {
        for (final c in value.trim().split(RegExp(r'\s+'))) {
          if (c.isNotEmpty) create.line('r.addClass(hostElement, ${dartString(c)});');
        }
      } else if (attr == 'style') {
        create.line(
            'ngx.parseStyle(${dartString(value)}).forEach((k, v) => ngx.setStyleProperty(r, hostElement, k, v));');
      } else if (attr.startsWith('animate.')) {
        final kind = animateKind(attr);
        if (kind != null) create.line('ngx.animate$kind(view, hostElement, ${dartString(value)});');
      } else {
        create.line('r.setAttribute(hostElement, ${dartString(attr)}, ${dartString(value)});');
      }
    });

    for (final (ev, expression, source) in events) {
      _enter(expression, source);
      final dom = ev.type != e.ParsedEventType.Animation && ev.type != e.ParsedEventType.LegacyAnimation;
      final tr = ExpressionTranslator(_HostScope(this,
          eventVar: dom && meta.isCompat ? compatDomEvent : r'$event',
          eventClass: dom && meta.isCompat && _usesPackageWeb(meta) ? webEventClass(ev.name) : null));
      late final body = tr.statements(ev.handler).join(' ');
      if (ev.type == e.ParsedEventType.Animation) {
        final kind = animateKind(ev.name);
        if (kind != null) create.line('ngx.animate${kind}Listener(view, hostElement, (\$event) { $body });');
        continue;
      }
      if (ev.type == e.ParsedEventType.LegacyAnimation) {
        // `(@trigger.done)` on the host: the component's renderer (Angular's
        // `ɵɵsyntheticHostListener`).
        create.line('ngx.listenLegacyAnimation(view, r, hostElement, '
            '${dartString('@${ev.name}.${ev.targetOrPhase}')}, (\$event) { $body });');
        continue;
      }
      final target = ev.targetOrPhase == null ? 'hostElement' : dartString(ev.targetOrPhase!);
      // A host listener returning false prevents the default action, as a
      // template listener does (Angular's `wrapListener`): NgForm's submit,
      // RouterLink's click. AngularDart ignores what the listeners return.
      final handler = _View._unwrap(ev.handler);
      final listener = meta.isCompat || handler is e.Chain || handler is e.EmptyExpr
          ? '(\$event) { $body }'
          : '(\$event) => ${tr.actionExpression(handler)}';
      final name = meta.isCompat ? keyCodeEventName(ev.name) : ev.name;
      create.line('view.listen($target, ${dartString(name)}, $listener);');
    }

    String? classStyling;
    String? styleStyling;
    for (final (p, expression, source) in boundProps) {
      _enter(expression, source);
      final bound = parser.createBoundElementProperty(meta.selector, p, true, false);
      final tr = ExpressionTranslator(scope);
      void bind(String code, String Function(String v) apply, String name) {
        final b = '_b${n++}';
        fields.add(meta.isCompat ? 'Object? $b;' : 'Object? $b = ngx.unset;');
        final v = 'v${n++}';
        update.line('final $v = $code;');
        // AngularDart directives compare as ngdart (ngxc.bindingUpdated).
        update.block(
            meta.isCompat ? 'if (ngxc.bindingUpdated($b, $v))' : 'if (ngx.bindingUpdated($b, $v, ${dartString(name)}))', () {
          update.line(apply(v));
          update.line('$b = $v;');
        });
      }

      switch (bound.type) {
        case e.BindingType.Property:
        case e.BindingType.TwoWay:
          if (bound.name == 'class' && meta.isCompat) {
            bind(tr.value(bound.value), (v) => 'ngxc.setClasses(r, hostElement, $v);', bound.name);
            continue;
          }
          if (bound.name == 'class') {
            classStyling ??= '_cls';
            update.line('($classStyling ??= ngx.ClassStyling(r, hostElement, ${dartString(host.attributes['class'] ?? '')})).setMap(${tr.value(bound.value)});');
            continue;
          }
          if (bound.name == 'style') {
            styleStyling ??= '_sty';
            update.line('($styleStyling ??= ngx.StyleStyling(r, hostElement, ${dartString(host.attributes['style'] ?? '')})).setMap(${tr.value(bound.value)});');
            continue;
          }
          final prop = gen._registry.getMappedPropName(bound.name);
          _checkProperty(prop);
          String sanitized(String v) {
            final code = _sanitize(_securityContexts(parser, bound.name, false), bound.name, v);
            return prop == 'src' ? 'ngx.hostSrc($code, view.sanitization, hostElement)' : code;
          }

          final code = tr.value(bound.value);
          bind(
              meta.isCompat ? code : sanitized(code),
              (v) => isAriaAttribute(bound.name)
                  ? 'ngx.setAttributeValue(r, hostElement, ${dartString(bound.name)}, $v);'
                  : 'r.setProperty(hostElement, ${dartString(prop)}, ${meta.isCompat ? sanitized(v) : v});',
              bound.name);
        case e.BindingType.Attribute:
          final (ns, local) = splitNsName(bound.name, false);
          final name = ns == null ? local : '$ns:$local';
          final conditional = meta.isCompat ? conditionalAttribute(local) : null;
          if (conditional != null) {
            bind(
                tr.condition(bound.value),
                (v) => "ngx.setAttributeValue(r, hostElement, ${dartString(conditional)}, $v ? '' : null"
                    "${ns == null ? '' : ', ${dartString(ns)}'});",
                'attr.$name');
            continue;
          }
          String sanitized(String v) {
            final code = _sanitize(_securityContexts(parser, name, true), name, v);
            return bound.name == 'src' ? 'ngx.hostSrc($code, view.sanitization, hostElement, attribute: true)' : code;
          }

          final code = tr.value(bound.value);
          bind(
              meta.isCompat ? code : sanitized(code),
              (v) => 'ngx.setAttributeValue(r, hostElement, ${dartString(local)}, ${meta.isCompat ? sanitized(v) : v}'
                  '${ns == null ? '' : ', ${dartString(ns)}'});',
              'attr.$name');
        case e.BindingType.Class when !meta.isCompat && props.any((p) => p.name == 'class'):
          classStyling ??= '_cls';
          update.line('($classStyling ??= ngx.ClassStyling(r, hostElement, ${dartString(host.attributes['class'] ?? '')}))'
              '.setProp(${dartString(bound.name)}, ${tr.condition(bound.value)});');
        case e.BindingType.Style when !meta.isCompat && props.any((p) => p.name == 'style'):
          styleStyling ??= '_sty';
          update.line('($styleStyling ??= ngx.StyleStyling(r, hostElement, ${dartString(host.attributes['style'] ?? '')}))'
              '.setProp(${dartString(bound.name)}, ${tr.value(bound.value)}'
              '${bound.unit == null ? '' : ', ${dartString(bound.unit!)}'});');
        case e.BindingType.Class:
          bind(
              tr.condition(bound.value),
              (v) =>
                  'if ($v) { r.addClass(hostElement, ${dartString(bound.name)}); } else { r.removeClass(hostElement, ${dartString(bound.name)}); }',
              bound.name);
        case e.BindingType.Style:
          final unit = bound.unit == null ? '' : ', ${dartString(bound.unit!)}';
          bind(tr.value(bound.value), (v) => 'ngx.applyStyleProp(r, hostElement, ${dartString(bound.name)}, $v$unit);',
              bound.name);
        case e.BindingType.LegacyAnimation:
          // `[@trigger]` on the host (Angular's `ɵɵsyntheticHostProperty`).
          bind(tr.value(bound.value), (v) => 'r.setProperty(hostElement, ${dartString('@${bound.name}')}, $v);',
              '@${bound.name}');
        case e.BindingType.Animation:
          // Evaluated when the animation runs, created once.
          final kind = animateKind(bound.name);
          if (kind != null)
            create.line('ngx.animate$kind(view, hostElement, () => ${tr.value(bound.value)});');
      }
    }
    if (classStyling != null) {
      fields.add('ngx.ClassStyling? $classStyling;');
    }
    if (styleStyling != null) {
      fields.add('ngx.StyleStyling? $styleStyling;');
    }
    fields.addAll(scope.fields);

    // TODO(typed-templates): host bindings (and content query functions) of
    // a generic directive read the instance instantiated to bounds; make
    // them generic over its type parameters like its views (reads of
    // members whose type uses a type parameter contravariantly fail the
    // runtime covariance check otherwise).
    out.block('final class $name extends ngx.HostBindings<${meta.typeName}>', () {
      for (final f in fields) {
        out.line(f);
      }
      if (create.toString().isNotEmpty) {
        out.line('@override');
        out.block('void create(${meta.typeName} instance, Object hostElement, ngx.View view)', () {
          out.line('final r = hostRenderer ?? view.renderer;');
          out.raw(_View._indent(create.toString(), '    '));
        });
      }
      if (update.toString().isNotEmpty) {
        out.line('@override');
        out.block('void update(${meta.typeName} instance, Object hostElement, ngx.View view)', () {
          out.line('final r = hostRenderer ?? view.renderer;');
          out.raw(_View._indent(update.toString(), '    '));
        });
      }
    });
    out.blank();
    return name;
  }

  /// Selector used to find the possible host elements. Without a selector
  /// (e.g. a host directive) any element may be the host: an attribute-only
  /// selector makes every known element a candidate, so the binding gets the
  /// strictest applicable sanitizer.
  String get _hostSelector {
    final selector = meta.selector;
    return selector == null || selector.trim().isEmpty ? '[_ngx-any-host]' : selector;
  }

  /// Port of `calcHostBindingSecurityContexts`: the contexts of the host
  /// property or attribute [name]. The host may not match the selector: the
  /// directive may be a host directive, or the superclass of another one,
  /// and the host of a dynamic component is any element. So a name that is
  /// sensitive on some element has the contexts of all of them, and the
  /// sanitizer chooses with the host at run time.
  List<SecurityContext> _securityContexts(BindingParser parser, String name, bool isAttribute) {
    final declared = parser.calcPossibleSecurityContexts(_hostSelector, name, isAttribute);
    final any = calcPossibleSecurityContexts(
        gen._registry, null, gen._registry.getMappedPropName(name), isAttribute);
    final sensitive = any.where((c) => c != SecurityContext.NONE);
    if (sensitive.isNotEmpty && (any.contains(SecurityContext.NONE) || sensitive.any((c) => !declared.contains(c)))) {
      return any;
    }
    return [
      for (final c in declared)
        if (c != SecurityContext.NONE) c
    ];
  }

  /// Wraps [code] with the sanitizer for the security contexts [contexts]
  /// of host property/attribute [name] on any element matching the
  /// directive's selector (Angular's `resolve_sanitizers` for host bindings).
  /// The concrete host element is only known at runtime, hence `'#host'`.
  String _sanitize(List<SecurityContext> contexts, String name, String code) {
    const host = 'ngx.dynamicHostTagName';
    final env = 'view.sanitization';
    final n = dartString(name);
    if (_hasCompositeUrlSecurityContext(contexts)) {
      return 'ngx.sanitizeUrlOrResourceUrl($code, $env, $host, $n, element: hostElement)';
    }
    switch (_onlySecurityContext(contexts)) {
      case SecurityContext.NONE:
        return code;
      case SecurityContext.HTML:
        return 'ngx.sanitizeHtml($code, $env, tagName: $host, propName: $n, element: hostElement)';
      case SecurityContext.STYLE:
        return 'ngx.sanitizeStyle($code, $env)';
      case SecurityContext.SCRIPT:
        return 'ngx.sanitizeScript($code, $env)';
      case SecurityContext.URL:
        return 'ngx.sanitizeUrl($code, $env)';
      case SecurityContext.RESOURCE_URL:
        return 'ngx.sanitizeResourceUrl($code, $env)';
      case SecurityContext.ATTRIBUTE_NO_BINDING:
        return 'ngx.validateAttribute($code, $env, $host, $n, element: hostElement, renderer: r, '
            'component: ${meta.name})';
    }
  }

  static bool _hasCompositeUrlSecurityContext(List<SecurityContext> contexts) {
    var url = false, resourceUrl = false, none = false;
    for (final c in contexts) {
      switch (c) {
        case SecurityContext.URL:
          url = true;
        case SecurityContext.RESOURCE_URL:
          resourceUrl = true;
        case SecurityContext.NONE:
          none = true;
        default:
          return false;
      }
    }
    return ((url || resourceUrl) && none) || (url && resourceUrl);
  }

  SecurityContext _onlySecurityContext(List<SecurityContext> contexts) {
    if (contexts.length < 2) return contexts.isEmpty ? SecurityContext.NONE : contexts.first;
    final nonNone = contexts.where((c) => c != SecurityContext.NONE).toList();
    if (nonNone.length > 1) {
      _error('ambiguous security context for host binding (${nonNone.join(', ')})');
      return nonNone.first;
    }
    return nonNone.isEmpty ? SecurityContext.NONE : nonNone.first;
  }
}

class _HostScope implements ExpressionScope, TypeChecks {
  _HostScope(this.compiler, {this.eventVar, this.eventClass});
  final _HostBindingsCompiler compiler;
  final List<String> fields = [];
  int _n = 0;

  @override
  final String? eventVar;

  /// See [_Scope.eventClass].
  final String? eventClass;

  @override
  String? get eventReceiver {
    if (eventClass == null) return eventVar == compatDomEvent ? _dynamicDomEvent : eventVar;
    compiler.usesWebTypes = true;
    return '(\$event.native as ngxw.$eventClass)';
  }

  @override
  String get contextExpr => 'instance';

  @override
  String? resolveLocal(String name) => null;

  @override
  bool get narrows => false;

  @override
  String? localKey(String name) => null;

  @override
  String? narrow(String key, String code) => null;

  @override
  String? memberType(String name) => ViewGenerator.memberType(compiler.meta, name);

  @override
  bool get angularDart => false;

  @override
  String? resolveExport(String name) => null;

  // AngularDart binds the static members of the class too.
  @override
  String? staticMember(String name) => _compatStaticMember(compiler.meta, name);

  @override
  void privateMember(e.ASTWithName ast, String name) =>
      compiler._error(privateMemberMessage(name, 'the host bindings'),
          code: 'NGX0003', start: ast.nameSpan.start, end: ast.nameSpan.end);

  @override
  void checkMember(e.ASTWithName ast, String name, {required bool isRoot}) {
    final meta = compiler.meta;
    if (!isRoot || name.isEmpty || name.startsWith('_')) return;
    if (compiler.certainTypes.isMissing(meta.library, meta.sourceUnit, meta.classInfo, name)) {
      compiler._error(missingMemberMessage(name, meta.name),
          code: 'NGX2339', start: ast.nameSpan.start, end: ast.nameSpan.end);
    }
  }

  // Not cached as in templates: a binding compares tear-offs by `==`.
  @override
  String? methodTearOff(String name) => null;

  @override
  String pipe(String name, String valueCode, List<String> argCodes, e.AST ast) {
    compiler._error('pipes are not allowed in host bindings', start: ast.sourceSpan.start, end: ast.sourceSpan.end);
    return 'null';
  }

  // AngularDart's literals are constants.
  @override
  String constantLiteral(String code) => compiler.meta.isCompat ? 'const $code' : pureFunction(const [], (_) => code);

  @override
  String pureFunction(List<String> argCodes, String Function(List<String> params) build) {
    final slot = '_pf${_n++}';
    fields.add('final $slot = ngx.PureSlot();');
    final n = argCodes.length;
    if (n == 0) return 'ngx.pureFunction0($slot, () => ${build(const [])})';
    if (n <= 4) {
      final params = [for (var i = 0; i < n; i++) 'a$i'];
      return 'ngx.pureFunction$n($slot, ${argCodes.join(', ')}, (${params.join(', ')}) => ${build(params)})';
    }
    final params = [for (var i = 0; i < n; i++) 'a[$i]'];
    return 'ngx.pureFunctionV($slot, [${argCodes.join(', ')}], (a) => ${build(params)})';
  }

  @override
  void error(String message, e.AST ast) =>
      compiler._error(message, start: ast.sourceSpan.start, end: ast.sourceSpan.end);

  // Angular maps the type-check block of host bindings to `host:` too.
  @override
  String withSourceSpan(String code, int start, int end) => compiler.spanned(code, start, end);
}

/// The `package:web` class of an element `<[tagName]>` (in [namespace]), as
/// ngx_compiler types element references (`identifierFromTagName`): a few
/// specific classes, `HTMLElement` for the other HTML elements, `Element`
/// otherwise (custom elements included).
String webElementClass(String tagName, String? namespace) {
  final name = tagName.toLowerCase();
  if (namespace == 'svg') return name == 'svg' ? 'SVGSVGElement' : 'Element';
  return _webElementClasses[name] ?? (_htmlTagNames.contains(name) ? 'HTMLElement' : 'Element');
}

/// The `package:web` class of the DOM event [name], as ngx_compiler types
/// `$event` (`nativeHtmlEventType`); `keydown.enter` is a `keydown`.
String webEventClass(String name) => _webEventClasses[name.split('.').first] ?? 'Event';

/// ngx_compiler's `_nativeEventTypes`.
const Map<String, String> _webEventClasses = {
  'animationend': 'AnimationEvent',
  'animationiteration': 'AnimationEvent',
  'animationstart': 'AnimationEvent',
  'blur': 'FocusEvent',
  'click': 'MouseEvent',
  'compositionend': 'CompositionEvent',
  'compositionstart': 'CompositionEvent',
  'compositionupdate': 'CompositionEvent',
  'contextmenu': 'MouseEvent',
  'copy': 'ClipboardEvent',
  'cut': 'ClipboardEvent',
  'dblclick': 'MouseEvent',
  'drag': 'DragEvent',
  'dragend': 'DragEvent',
  'dragenter': 'DragEvent',
  'dragleave': 'DragEvent',
  'dragover': 'DragEvent',
  'dragstart': 'DragEvent',
  'drop': 'DragEvent',
  'focus': 'FocusEvent',
  'focusin': 'FocusEvent',
  'focusout': 'FocusEvent',
  'gotpointercapture': 'PointerEvent',
  'input': 'InputEvent',
  'keydown': 'KeyboardEvent',
  'keypress': 'KeyboardEvent',
  'keyup': 'KeyboardEvent',
  'lostpointercapture': 'PointerEvent',
  'mousedown': 'MouseEvent',
  'mouseenter': 'MouseEvent',
  'mouseleave': 'MouseEvent',
  'mousemove': 'MouseEvent',
  'mouseout': 'MouseEvent',
  'mouseover': 'MouseEvent',
  'mouseup': 'MouseEvent',
  'paste': 'ClipboardEvent',
  'pointercancel': 'PointerEvent',
  'pointerdown': 'PointerEvent',
  'pointerenter': 'PointerEvent',
  'pointerleave': 'PointerEvent',
  'pointermove': 'PointerEvent',
  'pointerout': 'PointerEvent',
  'pointerover': 'PointerEvent',
  'pointerup': 'PointerEvent',
  'touchcancel': 'TouchEvent',
  'touchend': 'TouchEvent',
  'touchmove': 'TouchEvent',
  'touchstart': 'TouchEvent',
  'transitionend': 'TransitionEvent',
  'wheel': 'WheelEvent',
};

/// ngx_compiler's `_tagNameToIdentifier`.
const Map<String, String> _webElementClasses = {
  'a': 'HTMLAnchorElement',
  'area': 'HTMLAreaElement',
  'audio': 'HTMLAudioElement',
  'button': 'HTMLButtonElement',
  'canvas': 'HTMLCanvasElement',
  'div': 'HTMLDivElement',
  'form': 'HTMLFormElement',
  'iframe': 'HTMLIFrameElement',
  'input': 'HTMLInputElement',
  'image': 'HTMLImageElement',
  'media': 'HTMLMediaElement',
  'menu': 'HTMLMenuElement',
  'ol': 'HTMLOListElement',
  'option': 'HTMLOptionElement',
  'col': 'HTMLTableColElement',
  'row': 'HTMLTableRowElement',
  'select': 'HTMLSelectElement',
  'table': 'HTMLTableElement',
  'textarea': 'HTMLTextAreaElement',
  'ul': 'HTMLUListElement',
  'svg': 'SVGSVGElement',
};

/// The HTML elements of ngx_compiler (`_htmlTagNames`).
const Set<String> _htmlTagNames = {
  'a',
  'abbr',
  'acronym',
  'address',
  'applet',
  'area',
  'article',
  'aside',
  'audio',
  'b',
  'base',
  'basefont',
  'bdi',
  'bdo',
  'bgsound',
  'big',
  'blockquote',
  'body',
  'br',
  'button',
  'canvas',
  'caption',
  'center',
  'cite',
  'code',
  'col',
  'colgroup',
  'command',
  'data',
  'datalist',
  'dd',
  'del',
  'details',
  'dfn',
  'dialog',
  'dir',
  'div',
  'dl',
  'dt',
  'element',
  'em',
  'embed',
  'fieldset',
  'figcaption',
  'figure',
  'font',
  'footer',
  'form',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'head',
  'header',
  'hr',
  'i',
  'iframe',
  'img',
  'input',
  'ins',
  'kbd',
  'keygen',
  'label',
  'legend',
  'li',
  'link',
  'listing',
  'main',
  'map',
  'mark',
  'menu',
  'menuitem',
  'meta',
  'meter',
  'nav',
  'object',
  'ol',
  'optgroup',
  'option',
  'output',
  'p',
  'param',
  'picture',
  'pre',
  'progress',
  'q',
  'rp',
  'rt',
  'rtc',
  'ruby',
  's',
  'samp',
  'script',
  'section',
  'select',
  'shadow',
  'small',
  'source',
  'span',
  'strong',
  'style',
  'sub',
  'summary',
  'sup',
  'table',
  'tbody',
  'td',
  'template',
  'textarea',
  'tfoot',
  'th',
  'thead',
  'time',
  'title',
  'tr',
  'track',
  'tt',
  'u',
  'ul',
  'var',
  'video',
  'wbr',
};
