// Ported from angular/packages/compiler/src/i18n/serializers/placeholder.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

const Map<String, String> _TAG_TO_PLACEHOLDER_NAMES = <String, String>{
  'A': 'LINK',
  'B': 'BOLD_TEXT',
  'BR': 'LINE_BREAK',
  'EM': 'EMPHASISED_TEXT',
  'H1': 'HEADING_LEVEL1',
  'H2': 'HEADING_LEVEL2',
  'H3': 'HEADING_LEVEL3',
  'H4': 'HEADING_LEVEL4',
  'H5': 'HEADING_LEVEL5',
  'H6': 'HEADING_LEVEL6',
  'HR': 'HORIZONTAL_RULE',
  'I': 'ITALIC_TEXT',
  'LI': 'LIST_ITEM',
  'LINK': 'MEDIA_LINK',
  'OL': 'ORDERED_LIST',
  'P': 'PARAGRAPH',
  'Q': 'QUOTATION',
  'S': 'STRIKETHROUGH_TEXT',
  'SMALL': 'SMALL_TEXT',
  'SUB': 'SUBSTRIPT',
  'SUP': 'SUPERSCRIPT',
  'TBODY': 'TABLE_BODY',
  'TD': 'TABLE_CELL',
  'TFOOT': 'TABLE_FOOTER',
  'TH': 'TABLE_HEADER_CELL',
  'THEAD': 'TABLE_HEADER',
  'TR': 'TABLE_ROW',
  'TT': 'MONOSPACED_TEXT',
  'U': 'UNDERLINED_TEXT',
  'UL': 'UNORDERED_LIST',
};

final RegExp _NON_SNAKE_CHARS = RegExp('[^A-Z0-9]');

/// Creates unique names for placeholder with different content.
///
/// Returns the same placeholder name when the content is identical.
class PlaceholderRegistry {
  // Count the occurrence of the base name top generate a unique name
  final Map<String, int> _placeHolderNameCounts = <String, int>{};
  // Maps signature to placeholder names
  final Map<String, String> _signatureToName = <String, String>{};

  String getStartTagPlaceholderName(String tag, Map<String, String> attrs, bool isVoid) {
    final signature = _hashTag(tag, attrs, isVoid);
    final existing = _signatureToName[signature];
    if (existing != null && existing.isNotEmpty) return existing;

    final upperTag = tag.toUpperCase();
    final baseName = _TAG_TO_PLACEHOLDER_NAMES[upperTag] ?? 'TAG_$upperTag';
    final name = _generateUniqueName(isVoid ? baseName : 'START_$baseName');

    _signatureToName[signature] = name;

    return name;
  }

  String getCloseTagPlaceholderName(String tag) {
    final signature = _hashClosingTag(tag);
    final existing = _signatureToName[signature];
    if (existing != null && existing.isNotEmpty) return existing;

    final upperTag = tag.toUpperCase();
    final baseName = _TAG_TO_PLACEHOLDER_NAMES[upperTag] ?? 'TAG_$upperTag';
    final name = _generateUniqueName('CLOSE_$baseName');

    _signatureToName[signature] = name;

    return name;
  }

  String getPlaceholderName(String name, String content) {
    final upperName = name.toUpperCase();
    final signature = 'PH: $upperName=$content';
    final existing = _signatureToName[signature];
    if (existing != null && existing.isNotEmpty) return existing;

    final uniqueName = _generateUniqueName(upperName);
    _signatureToName[signature] = uniqueName;

    return uniqueName;
  }

  String getUniquePlaceholder(String name) => _generateUniqueName(name.toUpperCase());

  String getStartBlockPlaceholderName(String name, List<String> parameters) {
    final signature = _hashBlock(name, parameters);
    final existing = _signatureToName[signature];
    if (existing != null && existing.isNotEmpty) return existing;

    final placeholder = _generateUniqueName('START_BLOCK_${_toSnakeCase(name)}');
    _signatureToName[signature] = placeholder;
    return placeholder;
  }

  String getCloseBlockPlaceholderName(String name) {
    final signature = _hashClosingBlock(name);
    final existing = _signatureToName[signature];
    if (existing != null && existing.isNotEmpty) return existing;

    final placeholder = _generateUniqueName('CLOSE_BLOCK_${_toSnakeCase(name)}');
    _signatureToName[signature] = placeholder;
    return placeholder;
  }

  // Generate a hash for a tag - does not take attribute order into account
  String _hashTag(String tag, Map<String, String> attrs, bool isVoid) {
    final start = '<$tag';
    final names = attrs.keys.toList()..sort(_jsDefaultCompare);
    final strAttrs = names.map((name) => ' $name=${attrs[name]}').join('');
    final end = isVoid ? '/>' : '></$tag>';

    return start + strAttrs + end;
  }

  String _hashClosingTag(String tag) => _hashTag('/$tag', const <String, String>{}, false);

  String _hashBlock(String name, List<String> parameters) {
    // TS `parameters.sort()` sorts the caller's array in place (by UTF-16 code units).
    parameters.sort(_jsDefaultCompare);
    final params = parameters.isEmpty ? '' : ' (${parameters.join('; ')})';
    return '@$name$params {}';
  }

  String _hashClosingBlock(String name) => _hashBlock('close_$name', <String>[]);

  String _toSnakeCase(String name) => name.toUpperCase().replaceAll(_NON_SNAKE_CHARS, '_');

  String _generateUniqueName(String base) {
    final id = _placeHolderNameCounts[base];
    if (id == null) {
      _placeHolderNameCounts[base] = 1;
      return base;
    }

    _placeHolderNameCounts[base] = id + 1;
    return '${base}_$id';
  }
}

/// `Array.prototype.sort()` default comparator: compares UTF-16 code unit sequences, which is what
/// Dart's `String.compareTo` does.
int _jsDefaultCompare(String a, String b) => a.compareTo(b);
