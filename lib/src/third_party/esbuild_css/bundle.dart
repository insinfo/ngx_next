// Links a stylesheet and the ones it imports into one, like `esbuild
// --bundle` does for a CSS entry point: the CSS parts of esbuild v0.28.2
// `internal/linker/linker.go` (`findImportedFilesInCSSOrder`,
// `generateChunkCSS`, `wrapRulesWithConditions`, `generateSourceMapForChunk`,
// `maybeAppendLegalComments`).
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Porting note: the files of a bundle share one list of import records and
// one symbol table, so the tokens of one file can be printed within another
// (the conditions of its `@import`s) without being cloned and renumbered.

import 'dart:convert';

import 'ast.dart';
import 'compat.dart';
import 'data_url.dart';
import 'lexer.dart';
import 'log.dart';
import 'parser.dart';
import 'printer.dart';
import 'source_map.dart';

/// What a URL of a stylesheet is.
enum CssUrlKind {
  /// A `url()` token.
  url,

  /// An external `@import`.
  import,

  /// A `url()` that does not load anything, in the prelude of an at-rule
  /// (`@namespace`).
  unused;

  static CssUrlKind _of(ImportRecord r) => r.isUnused
      ? unused
      : r.isUrl
          ? url
          : import;
}

/// Returns the URL that replaces [url], at [start]..[end] of the stylesheet.
typedef CssUrlRewriter = String Function(String url, int start, int end, CssUrlKind kind);

/// [source] with its `url()` tokens rewritten by [rewrite], and otherwise as
/// written.
String rewriteCssUrls(String source, CssUrlRewriter rewrite) {
  final ast = parseCss(Log(), source, const ParserOptions());
  StringBuffer? out;
  var copied = 0;
  for (final r in _inOrder(ast.importRecords.where((r) => r.isUrl))) {
    final url = rewrite(r.path, r.start, r.end, CssUrlKind._of(r));
    if (url == r.path) continue;
    (out ??= StringBuffer())
      ..write(source.substring(copied, r.start))
      ..write(cssUrl(url));
    copied = r.end;
  }
  if (out == null) return source;
  return (out..write(source.substring(copied))).toString();
}

/// The URLs of the `@import`s of [source], with their offsets.
List<(String, int, int)> cssImports(String source) => [
      for (final r in _inOrder(parseCss(Log(), source, const ParserOptions()).importRecords))
        if (!r.isUrl) (r.path, r.start, r.end),
    ];

/// [records] in the order of the stylesheet, once each (the parser can read
/// a token twice).
List<ImportRecord> _inOrder(Iterable<ImportRecord> records) => {
      for (final r in records) r.start: r,
    }.values.toList()
      ..sort((a, b) => a.start.compareTo(b.start));

/// A stylesheet of a bundle. Files are compared by identity: the same file
/// imported twice must be the same object.
class CssFile {
  CssFile(
    this.source, {
    this.inputSourceMap,
    this.loadSourceMap,
    this.packagePath = '',
    this.comment,
    this.rewriteUrl,
    this.resolveImport,
  });

  final String source;

  /// The map of [source] back to its own sources (e.g. from Sass); mappings
  /// are composed through it like esbuild does.
  final InputSourceMap? inputSourceMap;

  /// Loads the map named by the `/*# sourceMappingURL=... */` comment when
  /// there is no [inputSourceMap] (`extractSourceMapFromComment`); returns
  /// null to ignore it.
  final InputSourceMap? Function(String url)? loadSourceMap;

  /// The path of a third-party stylesheet in its `node_modules` (e.g.
  /// `bootstrap/dist/css/bootstrap.css`), which names its legal comments;
  /// empty for first-party stylesheets.
  final String packagePath;

  /// The path in the `/* path */` comment before the rules of the file when
  /// not minifying whitespace (esbuild's "pretty path"); null: no comment.
  final String? comment;

  /// Returns the URL to print for each `url()` and external `@import`.
  final CssUrlRewriter? rewriteUrl;

  /// The stylesheet imported by the `@import` of [url] at [start]..[end];
  /// null when it is external (the rule is kept).
  final CssFile? Function(String url, int start, int end)? resolveImport;
}

final class CssBundleOptions {
  const CssBundleOptions({
    this.minifySyntax = true,
    this.minifyWhitespace = true,
    this.asciiOnly = true,
    this.legalComments = LegalComments.endOfFile,
    this.sourceMap = false,
    this.targets,
  });

  final bool minifySyntax;
  final bool minifyWhitespace;

  /// esbuild's default `charset` (ASCII): escape non-ASCII characters.
  final bool asciiOnly;
  final LegalComments legalComments;

  /// Whether to compute source mappings ([CssBundle.mappings]).
  final bool sourceMap;

  /// The browsers to convert the CSS for; null: the latest ones.
  final CssTargets? targets;
}

final class CssBundle {
  CssBundle(this.css, this.mappings, this.names, this.messages, this.sources);

  /// The CSS. It ends with a newline unless empty.
  final String css;

  /// The VLQ "mappings" of [css], when requested. Their source indexes refer
  /// to the concatenation, over [sources], of the sources of the input map,
  /// or of the file itself when it has none.
  final String? mappings;
  final List<String> names;

  /// The warnings of each file, in the order the files were parsed.
  final List<(CssFile, LogMessage)> messages;

  /// The files with mappings, with their input source map (the given one or
  /// the one [CssFile.loadSourceMap] loaded), if any.
  final List<(CssFile, InputSourceMap?)> sources;
}

/// A parsed file.
final class _Parsed {
  _Parsed(this.file, this.ast);
  final CssFile file;
  final CssAst ast;

  /// The internal files, by import record index.
  final Map<int, _Parsed> imports = {};
}

enum _Kind { source, layers, external }

/// esbuild `cssImportOrder`.
final class _Entry {
  _Entry(this.kind, this.conditions, {this.file, this.layers = const [], this.externalPath = ''});
  final _Kind kind;
  final List<ImportConditions> conditions;
  final _Parsed? file;
  final List<List<String>> layers;
  final String externalPath;
}

/// Bundles [entry] with the stylesheets it imports.
CssBundle bundleCss(CssFile entry, CssBundleOptions options) {
  final messages = <(CssFile, LogMessage)>[];
  final scope = ParserScope();

  final parserOptions = ParserOptions.forTargets(options.targets,
      minifySyntax: options.minifySyntax, minifyWhitespace: options.minifyWhitespace);

  // Scan: parse every reachable file once.
  final parsed = Map<CssFile, _Parsed>.identity();
  _Parsed parse(CssFile file) {
    final known = parsed[file];
    if (known != null) return known;
    final log = Log();
    final first = scope.importRecords.length;
    final ast = parseCss(
        log,
        file.source,
        parserOptions,
        scope);
    final result = parsed[file] = _Parsed(file, ast);
    final last = scope.importRecords.length;
    for (final m in log.messages) {
      messages.add((file, m));
    }
    final rewrite = file.rewriteUrl;
    for (var i = first; i < last; i++) {
      final r = scope.importRecords[i];
      if (!r.isUrl) {
        final imported = file.resolveImport?.call(r.path, r.start, r.end);
        if (imported != null) {
          result.imports[i] = parse(imported);
          continue;
        }
      }
      if (rewrite == null) continue;
      final url = rewrite(r.path, r.start, r.end, CssUrlKind._of(r));
      if (url == r.path) continue;
      r
        ..path = url
        ..isQuoted = url.isNotEmpty && !url.startsWith('data:');
    }
    return result;
  }

  final root = parse(entry);
  final order = _findImportedFilesInCssOrder(root, scope.importRecords);

  // Prepare the rules of each entry. Duplicate rules are removed across
  // files, from the last one to the first one.
  final records = scope.importRecords;
  final remover = options.minifySyntax ? DeadRuleRemover(records) : null;
  final asts = List<List<Rule>>.filled(order.length, const []);
  var hasCharset = false;
  for (var i = order.length - 1; i >= 0; i--) {
    final entry = order[i];
    switch (entry.kind) {
      case _Kind.layers:
        asts[i] = _wrapRulesWithConditions(
            [if (entry.layers.isNotEmpty) Rule(0, RAtLayer(entry.layers, null, 0))], entry.conditions);

      case _Kind.external:
        var path = entry.externalPath;
        // A chain of nested conditions cannot necessarily be joined: the
        // nesting is preserved with imports of data URL stylesheets.
        for (var k = entry.conditions.length - 1; k > 0; k--) {
          records.add(ImportRecord(path, 0, 0));
          final printer = CssPrinter(
              PrinterOptions(minifyWhitespace: options.minifyWhitespace, asciiOnly: options.asciiOnly))
            ..printAst([Rule(0, RAtImport(records.length - 1, entry.conditions[k]))], records, scope.symbols);
          path = shortestDataUrl('text/css', utf8.encode(printer.css.trim()));
        }
        records.add(ImportRecord(path, 0, 0));
        asts[i] = [
          Rule(0, RAtImport(records.length - 1, entry.conditions.isEmpty ? null : entry.conditions.first))
        ];

      case _Kind.source:
        // Filter out "@charset", "@import", and leading "@layer" rules.
        var rules = <Rule>[];
        var didFindAtImport = false;
        var didFindAtLayer = false;
        for (final rule in entry.file!.ast.rules) {
          switch (rule.data) {
            case RAtCharset():
              hasCharset = true;
              continue;
            case RAtLayer():
              didFindAtLayer = true;
            case RAtImport():
              if (!didFindAtImport) {
                didFindAtImport = true;
                if (didFindAtLayer) {
                  // The pre-import layers already are an entry of the order.
                  rules = [
                    for (final r in rules)
                      if (r.data is! RAtLayer) r
                  ];
                }
              }
              continue;
            default:
          }
          rules.add(rule);
        }
        rules = _wrapRulesWithConditions(rules, entry.conditions);
        asts[i] = remover == null ? rules : remover.removeDeadRulesInPlace(rules);
    }
  }

  final printerOptions = PrinterOptions(
    minifyWhitespace: options.minifyWhitespace,
    asciiOnly: options.asciiOnly,
    legalComments: options.legalComments,
  );
  final out = StringBuffer();
  final map = options.sourceMap ? MappingsJoiner() : null;
  final sources = <(CssFile, InputSourceMap?)>[];
  final sourcesIndex = Map<CssFile, int>.identity();
  var nextSourcesIndex = 0;
  final legalComments = <(CssFile, List<String>)>[];
  var newlineBeforeComment = false;
  void write(String text) {
    out.write(text);
    map?.advance(text);
  }

  // "@charset" is the only thing that comes before "@import".
  if (hasCharset) {
    final printer = CssPrinter(printerOptions)..printAst([Rule(0, RAtCharset('UTF-8'))], const [], const []);
    write(printer.css);
    newlineBeforeComment = true;
  }

  for (var i = 0; i < order.length; i++) {
    final file = order[i].file;
    final printer = CssPrinter(printerOptions);
    ChunkBuilder? builder;
    InputSourceMap? inputMap;
    if (file != null && map != null) {
      inputMap = file.file.inputSourceMap;
      final comment = file.ast.sourceMapComment;
      if (inputMap == null && comment != null) inputMap = file.file.loadSourceMap?.call(comment);
      builder = printer.builder = ChunkBuilder(lineStarts(file.file.source), inputMap);
    }
    printer.printAst(asts[i], records, scope.symbols);
    final css = printer.css;

    if (file != null) {
      if (printer.extractedLegalComments.isNotEmpty) {
        legalComments.add((file.file, printer.extractedLegalComments));
      }
      if (!options.minifyWhitespace && file.file.comment != null) {
        write('${newlineBeforeComment ? '\n' : ''}/* ${file.file.comment} */\n');
      }
    }
    if (css.isNotEmpty) newlineBeforeComment = true;

    if (builder != null) {
      final mappings = builder.generate();
      if (mappings.codeUnits.every((c) => c == 0x3B /* ; */)) {
        // Nothing to map (esbuild's `ShouldIgnore`): what follows the
        // previous file must not be mapped to it.
        if (css.isNotEmpty) map!.addNullMapping();
      } else {
        final index = sourcesIndex.putIfAbsent(file!.file, () {
          final index = nextSourcesIndex;
          nextSourcesIndex += inputMap?.sources.length ?? 1;
          sources.add((file.file, inputMap));
          return index;
        });
        map!.add(builder, mappings, index);
      }
    }
    write(css);
  }

  // Make sure the file ends with a newline.
  var css = out.toString();
  if (css.isNotEmpty && !css.endsWith('\n')) css += '\n';
  if (options.legalComments == LegalComments.endOfFile) css += _legalComments(legalComments);
  return CssBundle(css, map?.mappings, map?.names ?? const [], messages, sources);
}

/// esbuild `findImportedFilesInCSSOrder`.
List<_Entry> _findImportedFilesInCssOrder(_Parsed entry, List<ImportRecord> records) {
  var order = <_Entry>[];
  var hasExternalImport = false;

  void visit(_Parsed file, List<_Parsed> visited, List<ImportConditions> wrapping) {
    // "Check for a cycle in our import chain. If we encounter a stylesheet in
    // our parent chain with the same URL, then just bail." (WebKit)
    if (visited.contains(file)) return;
    visited = [...visited, file];

    // Any pre-import layers come first.
    if (file.ast.layersPreImport.isNotEmpty) {
      order.add(_Entry(_Kind.layers, wrapping, layers: file.ast.layersPreImport));
    }

    for (final rule in file.ast.rules) {
      final data = rule.data;
      if (data is! RAtImport) continue;
      // If this import has conditions, the entire imported subtree is wrapped
      // in all of them.
      final conditions = data.importConditions;
      final nested = conditions == null ? wrapping : [...wrapping, conditions];
      final imported = file.imports[data.importRecordIndex];
      if (imported != null) {
        visit(imported, visited, nested);
      } else {
        order.add(_Entry(_Kind.external, nested, externalPath: records[data.importRecordIndex].path));
        hasExternalImport = true;
      }
    }

    // Accumulate imports in depth-first postorder.
    order.add(_Entry(_Kind.source, wrapping, file: file));
  }

  visit(entry, const [], const []);

  // "@import" rules are only valid at the top of the file: hoist the external
  // ones, even though doing so changes the order of CSS evaluation.
  if (hasExternalImport) {
    final hoisted = <_Entry>[];
    final rest = <_Entry>[];
    var isAtLayerPrefix = true;
    for (final e in order) {
      (e.kind == _Kind.external || (e.kind == _Kind.layers && isAtLayerPrefix) ? hoisted : rest).add(e);
      if (e.kind != _Kind.layers) isAtLayerPrefix = false;
    }
    order = [...hoisted, ...rest];
  }

  // If there are duplicate copies of an imported file, replace all but the
  // last copy with just the layers that are in that file.
  final sourceDuplicates = Map<_Parsed, List<int>>.identity();
  final externalDuplicates = <String, List<int>>{};
  for (var i = order.length - 1; i >= 0; i--) {
    final e = order[i];
    if (e.kind == _Kind.layers) continue;
    final source = e.kind == _Kind.source;
    final duplicates = source
        ? sourceDuplicates.putIfAbsent(e.file!, () => [])
        : externalDuplicates.putIfAbsent(e.externalPath, () => []);
    if (duplicates.any((j) => _isConditionalImportRedundant(e.conditions, order[j].conditions))) {
      // An external one can still introduce layers by its conditions.
      order[i] =
          _Entry(_Kind.layers, e.conditions, layers: source ? e.file!.ast.layersPostImport : const []);
    } else {
      duplicates.add(i);
    }
  }

  // Then remove redundant "@layer" rules. This loop goes forward because
  // "@layer" takes effect at the first copy.
  var wip = <_Entry>[];
  final layerDuplicates = <(List<List<String>>, List<int>)>[];
  nextForward:
  for (var e in order) {
    // Simplify the conditions since we know they only wrap "@layer".
    if (e.kind == _Kind.layers) {
      var conditions = e.conditions;
      var layers = e.layers;

      // Truncate the conditions at the first anonymous layer.
      for (var i = 0; i < conditions.length; i++) {
        if (conditions[i].layers.length == 1 && conditions[i].layers[0].children == null) {
          conditions = conditions.sublist(0, i);
          layers = const [];
          break;
        }
      }

      // Without layer names, the conditions after the last layer have no
      // effect.
      if (layers.isEmpty) {
        var end = conditions.length;
        while (end > 0 && conditions[end - 1].layers.isEmpty) {
          end--;
        }
        conditions = conditions.sublist(0, end);
      }

      // Remove unnecessary entries entirely.
      if (conditions.isEmpty && layers.isEmpty) continue;
      e = _Entry(_Kind.layers, conditions, layers: layers);
    }

    // Omit redundant "@layer" rules with the same set of layer names. This
    // tests all entries because sometimes non-layer ones can make following
    // layer ones redundant.
    final key = e.kind == _Kind.source ? e.file!.ast.layersPostImport : e.layers;
    var entry = layerDuplicates.where((d) => _layersEqual(d.$1, key)).firstOrNull;
    if (entry == null) layerDuplicates.add(entry = (key, []));
    final duplicates = entry.$2;
    for (var j = duplicates.length - 1; j >= 0; j--) {
      final index = duplicates[j];
      if (!_isConditionalImportRedundant(e.conditions, wip[index].conditions)) continue;
      if (e.kind != _Kind.layers) {
        // An empty layer followed immediately by a full layer with everything
        // else identical does not need to be emitted.
        if (j == duplicates.length - 1 &&
            index == wip.length - 1 &&
            wip[index].kind == _Kind.layers &&
            _importConditionsAreEqual(e.conditions, wip[index].conditions)) {
          // Remove the previous entry and then overwrite it below.
          duplicates.removeLast();
          wip.removeLast();
          break;
        }

        // Non-layer entries still need to be present because they have other
        // side effects beside inserting things in the layer order.
        wip.add(e);
      }
      continue nextForward;
    }
    duplicates.add(wip.length);
    wip.add(e);
  }
  order = wip;

  // Finally, merge adjacent "@layer" rules with identical conditions.
  wip = [];
  for (final e in order) {
    if (e.kind == _Kind.layers && wip.isNotEmpty) {
      final prev = wip.last;
      if (prev.kind == _Kind.layers && _importConditionsAreEqual(prev.conditions, e.conditions)) {
        wip.last = _Entry(_Kind.layers, prev.conditions, layers: [...prev.layers, ...e.layers]);
        continue;
      }
    }
    wip.add(e);
  }
  return wip;
}

bool _layersEqual(List<List<String>> a, List<List<String>> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].length != b[i].length) return false;
    for (var j = 0; j < a[i].length; j++) {
      if (a[i][j] != b[i][j]) return false;
    }
  }
  return true;
}

bool _importConditionsAreEqual(List<ImportConditions> a, List<ImportConditions> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!tokensEqualIgnoringWhitespace(a[i].layers, b[i].layers) ||
        !tokensEqualIgnoringWhitespace(a[i].supports, b[i].supports) ||
        !mediaQueriesEqualIgnoringWhitespace(a[i].queries, b[i].queries)) {
      return false;
    }
  }
  return true;
}

/// Whether the earlier of two "@import" rules for the same file is masked by
/// the later one: the later one's condition list is a prefix of the earlier
/// one's.
bool _isConditionalImportRedundant(List<ImportConditions> earlier, List<ImportConditions> later) {
  if (later.length > earlier.length) return false;
  for (var i = 0; i < later.length; i++) {
    final a = earlier[i];
    final b = later[i];

    // Only compare "@supports" and "@media" if "@layers" is equal.
    if (tokensEqualIgnoringWhitespace(a.layers, b.layers)) {
      final sameSupports = tokensEqualIgnoringWhitespace(a.supports, b.supports);
      final sameMedia = mediaQueriesEqualIgnoringWhitespace(a.queries, b.queries);
      if (sameSupports && sameMedia) continue;
      // The later one applies in all cases where the earlier one applies.
      if (sameMedia && b.supports.isEmpty) continue;
      if (sameSupports && b.queries.isEmpty) continue;
    }
    return false;
  }
  return true;
}

/// esbuild `wrapRulesWithConditions`.
List<Rule> _wrapRulesWithConditions(List<Rule> rules, List<ImportConditions> conditions) {
  for (var i = conditions.length - 1; i >= 0; i--) {
    final item = conditions[i];

    // Generate "@layer" wrappers. Note that empty "@layer" rules still have a
    // side effect (they set the layer order) so they cannot be removed.
    for (final t in item.layers) {
      // Omit an empty "@layer {}" entirely.
      if (rules.isEmpty && t.children == null) continue;
      // Generate "@layer foo;" instead of "@layer foo {}".
      rules = [Rule(importConditionsLoc, RKnownAt('layer', t.children ?? const [], rules.isEmpty ? null : rules, 0))];
    }

    // Empty "@supports" and "@media" rules have no effect.
    if (rules.isNotEmpty) {
      for (final t in item.supports) {
        rules = [
          Rule(importConditionsLoc, RKnownAt('supports', [t.copyWith(kind: T.openParen, text: '(')], rules, 0))
        ];
      }
    }
    if (rules.isNotEmpty && item.queries.isNotEmpty) {
      rules = [Rule(importConditionsLoc, RAtMedia(item.queries, rules, 0))];
    }
  }
  return rules;
}

/// esbuild `maybeAppendLegalComments`, for `eof`.
String _legalComments(List<(CssFile, List<String>)> list) {
  final firstParty = <String>{};
  // By their comments: the packages that have them.
  final thirdParty = <String, (List<String>, List<String>)>{};
  for (final (file, comments) in list) {
    if (file.packagePath.isEmpty) {
      firstParty.addAll(comments);
    } else {
      thirdParty.putIfAbsent(comments.join('\x00'), () => ([], comments)).$1.add(file.packagePath);
    }
  }
  final out = StringBuffer();
  for (final comment in firstParty) {
    out
      ..write(escapeClosingTag(comment, '/style'))
      ..write('\n');
  }
  if (thirdParty.isEmpty) return out.toString();
  out.write('/*! Bundled license information:\n');
  for (final (packages, comments) in thirdParty.values) {
    out.write('\n');
    for (final path in packages) {
      out.write('${escapeClosingTag(path, '/style')}:\n');
    }
    for (var comment in comments) {
      comment = escapeClosingTag(comment, '/style');
      if (comment.startsWith('//')) {
        out.write('  (*${comment.substring(2)} *)\n');
      } else if (comment.startsWith('/*') && comment.endsWith('*/')) {
        out.write('  (${comment.substring(1, comment.length - 1).replaceAll('\n', '\n  ')})\n');
      }
    }
  }
  out.write('*/\n');
  return out.toString();
}
