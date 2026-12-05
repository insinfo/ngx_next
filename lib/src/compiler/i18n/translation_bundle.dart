// Ported from angular/packages/compiler/src/i18n/translation_bundle.ts
// (and `MissingTranslationStrategy` from angular/packages/compiler/src/core.ts, `Console` from
// angular/packages/compiler/src/util.ts).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_parser.dart';
import '../ml_parser/lexer.dart' show TokenizeOptions;
import '../parse_util.dart';
import 'i18n_ast.dart' as i18n;
import 'js_compat.dart';
import 'serializers/serializer.dart';
import 'serializers/xml_helper.dart' show escapeXml;

/// How to handle a message without translation (TS `MissingTranslationStrategy` of core.ts:
/// `Error = 0`, `Warning = 1`, `Ignore = 2`).
enum MissingTranslationStrategy { error, warning, ignore }

/// Minimal console used to report warnings (TS `Console` of util.ts).
abstract interface class I18nConsole {
  void warn(String message);
}

/// Thrown by [TranslationBundle.get] when converting a translation reports errors.
class TranslationBundleError extends Error {
  TranslationBundleError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A container for translated messages
class TranslationBundle {
  TranslationBundle(
    I18nNodesByMsgId? i18nNodesByMsgId,
    String? locale,
    this.digest, [
    this.mapperFactory,
    MissingTranslationStrategy missingTranslationStrategy = MissingTranslationStrategy.warning,
    I18nConsole? console,
  ]) : _i18nNodesByMsgId = i18nNodesByMsgId ?? I18nNodesByMsgId() {
    _i18nToHtml = _I18nToHtmlVisitor(
      _i18nNodesByMsgId,
      locale,
      digest,
      mapperFactory,
      missingTranslationStrategy,
      console,
    );
  }

  final I18nNodesByMsgId _i18nNodesByMsgId;
  final String Function(i18n.Message m) digest;
  final PlaceholderMapper? Function(i18n.Message m)? mapperFactory;
  late final _I18nToHtmlVisitor _i18nToHtml;

  // Creates a `TranslationBundle` by parsing the given `content` with the `serializer`.
  static TranslationBundle load(
    String content,
    String url,
    Serializer serializer,
    MissingTranslationStrategy missingTranslationStrategy, [
    I18nConsole? console,
  ]) {
    final result = serializer.load(content, url);
    String digestFn(i18n.Message m) => serializer.digest(m);
    PlaceholderMapper? mapperFactory(i18n.Message m) => serializer.createNameMapper(m);
    return TranslationBundle(
      result.i18nNodesByMsgId,
      result.locale,
      digestFn,
      mapperFactory,
      missingTranslationStrategy,
      console,
    );
  }

  // Returns the translation as HTML nodes from the given source message.
  List<html.Node> get(i18n.Message srcMsg) {
    final result = _i18nToHtml.convert(srcMsg);

    if (result.errors.isNotEmpty) {
      throw TranslationBundleError(result.errors.join('\n'));
    }

    return result.nodes;
  }

  bool has(i18n.Message srcMsg) => _i18nNodesByMsgId.containsKey(digest(srcMsg));
}

class _ConvertResult {
  _ConvertResult(this.nodes, this.errors);

  final List<html.Node> nodes;
  final List<ParseError> errors;
}

class _Context {
  _Context(this.msg, this.mapper);

  final i18n.Message? msg;
  final String Function(String name)? mapper;
}

class _I18nToHtmlVisitor implements i18n.Visitor {
  _I18nToHtmlVisitor(
    this._i18nNodesByMsgId,
    this._locale,
    this._digest,
    this._mapperFactory,
    this._missingTranslationStrategy,
    this._console,
  );

  final I18nNodesByMsgId _i18nNodesByMsgId;
  final String? _locale;
  final String Function(i18n.Message m) _digest;
  final PlaceholderMapper? Function(i18n.Message m)? _mapperFactory;
  final MissingTranslationStrategy _missingTranslationStrategy;
  final I18nConsole? _console;

  // (re)set by convert()
  i18n.Message? _srcMsg;
  final List<ParseError> _errors = <ParseError>[];
  final List<_Context> _contextStack = <_Context>[];
  String Function(String name)? _mapper;

  i18n.Message get _src => _srcMsg!;

  _ConvertResult convert(i18n.Message srcMsg) {
    _contextStack.clear();
    _errors.clear();

    // i18n to text
    final text = _convertToText(srcMsg);

    // text to html
    final url = srcMsg.nodes[0].sourceSpan.start.file.url;
    final parsed =
        HtmlParser().parse(text, url, const TokenizeOptions(tokenizeExpansionForms: true));

    return _ConvertResult(parsed.rootNodes, <ParseError>[..._errors, ...parsed.errors]);
  }

  @override
  String visitText(i18n.Text text, [Object? context]) {
    // `convert()` uses an `HtmlParser` to return `html.Node`s
    // we should then make sure that any special characters are escaped
    return escapeXml(text.value);
  }

  @override
  String visitContainer(i18n.Container container, [Object? context]) =>
      container.children.map((n) => n.visit(this)).join('');

  @override
  String visitIcu(i18n.Icu icu, [Object? context]) {
    final cases = [for (final k in jsObjectKeys(icu.cases)) '$k {${icu.cases[k]!.visit(this)}}'];

    // TODO(vicb): Once all format switch to using expression placeholders
    // we should throw when the placeholder is not in the source message
    final placeholder = _src.placeholders[icu.expression];
    final exp = placeholder != null ? placeholder.text : icu.expression;

    return '{$exp, ${icu.type}, ${cases.join(' ')}}';
  }

  @override
  String visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    final phName = _mapper!(ph.name);
    final placeholder = _src.placeholders[phName];
    if (placeholder != null) {
      return placeholder.text;
    }

    final message = _src.placeholderToMessage[phName];
    if (message != null) {
      return _convertToText(message);
    }

    _addError(ph, 'Unknown placeholder "${ph.name}"');
    return '';
  }

  // Loaded message contains only placeholders (vs tag and icu placeholders).
  // However when a translation can not be found, we need to serialize the source message
  // which can contain tag placeholders
  @override
  String visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) {
    final tag = ph.tag;
    final attrs =
        jsObjectKeys(ph.attrs).map((name) => '$name="${ph.attrs[name]}"').join(' ');
    if (ph.isVoid) {
      return '<$tag $attrs/>';
    }
    final children = ph.children.map((c) => c.visit(this)).join('');
    return '<$tag $attrs>$children</$tag>';
  }

  // Loaded message contains only placeholders (vs tag and icu placeholders).
  // However when a translation can not be found, we need to serialize the source message
  // which can contain tag placeholders
  @override
  String visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    // An ICU placeholder references the source message to be serialized
    return _convertToText(_src.placeholderToMessage[ph.name]!);
  }

  @override
  String visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    final params = ph.parameters.isEmpty ? '' : ' (${ph.parameters.join('; ')})';
    final children = ph.children.map((c) => c.visit(this)).join('');
    return '@${ph.name}$params {$children}';
  }

  /// Convert a source message to a translated text string:
  /// - text nodes are replaced with their translation,
  /// - placeholders are replaced with their content,
  /// - ICU nodes are converted to ICU expressions.
  String _convertToText(i18n.Message srcMsg) {
    final id = _digest(srcMsg);
    final mapper = _mapperFactory != null ? _mapperFactory(srcMsg) : null;
    List<i18n.Node> nodes;

    _contextStack.add(_Context(_srcMsg, _mapper));
    _srcMsg = srcMsg;

    final translated = _i18nNodesByMsgId.containsKey(id) ? _i18nNodesByMsgId[id] : null;
    if (translated != null) {
      // When there is a translation use its nodes as the source
      // And create a mapper to convert serialized placeholder names to internal names
      nodes = translated;
      // TS: `mapper.toInternalName(name)!` (a missing mapping yields `undefined`, which is then
      // looked up as the "undefined" placeholder and reported as unknown).
      _mapper = (String name) =>
          mapper != null ? (mapper.toInternalName(name) ?? 'undefined') : name;
    } else {
      // When no translation has been found
      // - report an error / a warning / nothing,
      // - use the nodes from the original message
      // - placeholders are already internal and need no mapper
      if (_missingTranslationStrategy == MissingTranslationStrategy.error) {
        final ctx = _locale != null && _locale.isNotEmpty ? ' for locale "$_locale"' : '';
        _addError(srcMsg.nodes[0], 'Missing translation for message "$id"$ctx');
      } else if (_console != null &&
          _missingTranslationStrategy == MissingTranslationStrategy.warning) {
        final ctx = _locale != null && _locale.isNotEmpty ? ' for locale "$_locale"' : '';
        _console.warn('Missing translation for message "$id"$ctx');
      }
      nodes = srcMsg.nodes;
      _mapper = (String name) => name;
    }
    final text = nodes.map((node) => node.visit(this)).join('');
    final context = _contextStack.removeLast();
    _srcMsg = context.msg;
    _mapper = context.mapper;
    return text;
  }

  void _addError(i18n.Node el, String msg) {
    _errors.add(ParseError(el.sourceSpan, msg));
  }
}
