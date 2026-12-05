// Ported from angular/packages/compiler/src/i18n/serializers/serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../i18n_ast.dart' as i18n;

/// The result of [Serializer.load]: the target locale (if the file declares one) and the
/// translated i18n nodes keyed by message id.
class LoadResult {
  LoadResult(this.locale, this.i18nNodesByMsgId);

  final String? locale;
  final I18nNodesByMsgId i18nNodesByMsgId;
}

/// Translated i18n nodes keyed by message id.
///
/// A plain `Map` for most formats. XTB files are converted lazily (upstream defines lazy getters
/// on the object) so that messages that do not originate from Angular and can't be lexed don't
/// fail the whole load; [I18nNodesByMsgId.lazy] models that.
class I18nNodesByMsgId {
  I18nNodesByMsgId([Map<String, List<i18n.Node>>? nodes])
      : _nodes = nodes ?? <String, List<i18n.Node>>{},
        _factories = null;

  /// Values are computed (and cached) on first access with the given factories.
  I18nNodesByMsgId.lazy(Map<String, List<i18n.Node> Function()> factories)
      : _nodes = <String, List<i18n.Node>>{},
        _factories = factories;

  final Map<String, List<i18n.Node>> _nodes;
  final Map<String, List<i18n.Node> Function()>? _factories;

  bool containsKey(String msgId) =>
      _nodes.containsKey(msgId) || (_factories?.containsKey(msgId) ?? false);

  List<i18n.Node>? operator [](String msgId) {
    final value = _nodes[msgId];
    if (value != null) return value;
    final factory = _factories?[msgId];
    if (factory == null) return null;
    return _nodes[msgId] = factory();
  }

  void operator []=(String msgId, List<i18n.Node> nodes) {
    if (_factories != null && _factories.containsKey(msgId)) {
      throw StateError('Could not overwrite an XTB translation');
    }
    _nodes[msgId] = nodes;
  }

  Iterable<String> get keys => _factories == null ? _nodes.keys : _factories.keys;

  int get length => keys.length;
}

abstract class Serializer {
  // - The `placeholders` and `placeholderToMessage` properties are irrelevant in the input messages
  // - The `id` contains the message id that the serializer is expected to use
  // - Placeholder names are already map to public names using the provided mapper
  String write(List<i18n.Message> messages, String? locale);

  LoadResult load(String content, String url);

  String digest(i18n.Message message);

  // Creates a name mapper, see `PlaceholderMapper`
  // Returning `null` means that no name mapping is used.
  PlaceholderMapper? createNameMapper(i18n.Message message) => null;
}

/// A `PlaceholderMapper` converts placeholder names from internal to serialized representation and
/// back.
///
/// It should be used for serialization format that put constraints on the placeholder names.
abstract interface class PlaceholderMapper {
  String? toPublicName(String internalName);

  String? toInternalName(String publicName);
}

/// A simple mapper that take a function to transform an internal name to a public name
class SimplePlaceholderMapper extends i18n.RecurseVisitor implements PlaceholderMapper {
  // create a mapping from the message
  SimplePlaceholderMapper(i18n.Message message, this._mapName) {
    for (final node in message.nodes) {
      node.visit(this);
    }
  }

  final String Function(String name) _mapName;
  final Map<String, String> _internalToPublic = <String, String>{};
  // `num` so that the (degenerate) JS `undefined + 1 = NaN` case is reproduced exactly.
  final Map<String, num> _publicToNextId = <String, num>{};
  final Map<String, String> _publicToInternal = <String, String>{};

  @override
  String? toPublicName(String internalName) => _internalToPublic[internalName];

  @override
  String? toInternalName(String publicName) => _publicToInternal[publicName];

  @override
  Object? visitText(i18n.Text text, [Object? context]) => null;

  @override
  Object? visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) {
    _visitPlaceholderName(ph.startName);
    super.visitTagPlaceholder(ph, context);
    _visitPlaceholderName(ph.closeName);
    return null;
  }

  @override
  Object? visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    _visitPlaceholderName(ph.name);
    return null;
  }

  @override
  Object? visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    _visitPlaceholderName(ph.startName);
    super.visitBlockPlaceholder(ph, context);
    _visitPlaceholderName(ph.closeName);
    return null;
  }

  @override
  Object? visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    _visitPlaceholderName(ph.name);
    return null;
  }

  // XMB placeholders could only contains A-Z, 0-9 and _
  void _visitPlaceholderName(String internalName) {
    if (internalName.isEmpty || _internalToPublic.containsKey(internalName)) {
      return;
    }

    var publicName = _mapName(internalName);

    if (_publicToInternal.containsKey(publicName)) {
      // Create a new XMB when it has already been used
      final nextId = _publicToNextId[publicName];
      // A suffixed public name (`FOO_1`) produced again by `mapName` has no counter: JS yields
      // `FOO_1_undefined` and stores `NaN`.
      _publicToNextId[publicName] = nextId == null ? double.nan : nextId + 1;
      publicName = '${publicName}_${nextId ?? 'undefined'}';
    } else {
      _publicToNextId[publicName] = 1;
    }

    _internalToPublic[internalName] = publicName;
    _publicToInternal[publicName] = internalName;
  }
}
