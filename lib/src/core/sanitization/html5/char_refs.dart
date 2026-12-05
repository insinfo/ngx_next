// Character references of the WHATWG HTML tokenizer
// (https://html.spec.whatwg.org/multipage/parsing.html#character-reference-state,
// https://html.spec.whatwg.org/multipage/named-characters.html).
//
// The named-reference table is the one of the ported Angular markup parser
// (compiler/ml_parser/entities.dart, generated from the WHATWG
// `entities.json`, keys without `&`/`;`). It was verified against the WHATWG
// table: identical names and values, plus Angular's non-standard `ngsp`
// pseudo-entity, which is excluded here. The WHATWG table additionally lists
// the 106 legacy names that are recognised without a trailing semicolon;
// they are [legacyNamedCharacterReferences].
library;

import '../../../compiler/ml_parser/entities.dart' show NAMED_ENTITIES;

/// Names (without `&`) that the WHATWG table also lists without a trailing
/// `;` (https://html.spec.whatwg.org/entities.json, keys without `;`).
const Set<String> legacyNamedCharacterReferences = {
  'AElig', 'AMP', 'Aacute', 'Acirc', 'Agrave', 'Aring', 'Atilde', 'Auml', //
  'COPY', 'Ccedil', 'ETH', 'Eacute', 'Ecirc', 'Egrave', 'Euml', 'GT', //
  'Iacute', 'Icirc', 'Igrave', 'Iuml', 'LT', 'Ntilde', 'Oacute', 'Ocirc', //
  'Ograve', 'Oslash', 'Otilde', 'Ouml', 'QUOT', 'REG', 'THORN', 'Uacute', //
  'Ucirc', 'Ugrave', 'Uuml', 'Yacute', 'aacute', 'acirc', 'acute', 'aelig', //
  'agrave', 'amp', 'aring', 'atilde', 'auml', 'brvbar', 'ccedil', 'cedil', //
  'cent', 'copy', 'curren', 'deg', 'divide', 'eacute', 'ecirc', 'egrave', //
  'eth', 'euml', 'frac12', 'frac14', 'frac34', 'gt', 'iacute', 'icirc', //
  'iexcl', 'igrave', 'iquest', 'iuml', 'laquo', 'lt', 'macr', 'micro', //
  'middot', 'nbsp', 'not', 'ntilde', 'oacute', 'ocirc', 'ograve', 'ordf', //
  'ordm', 'oslash', 'otilde', 'ouml', 'para', 'plusmn', 'pound', 'quot', //
  'raquo', 'reg', 'sect', 'shy', 'sup1', 'sup2', 'sup3', 'szlig', 'thorn', //
  'times', 'uacute', 'ucirc', 'ugrave', 'uml', 'uuml', 'yacute', 'yen', 'yuml',
};

/// Length of the longest legacy (semicolon-less) name.
const int maxLegacyNameLength = 6;

/// Length of the longest WHATWG name without `&`/`;`
/// (`CounterClockwiseContourIntegral`).
const int maxNamedReferenceLength = 31;

/// Names of [NAMED_ENTITIES] that are not WHATWG named character references.
const Set<String> _nonStandardNames = {'ngsp'};

/// The replacement text of the named character reference `&name;`, or null.
String? namedCharacterReference(String name) {
  if (_nonStandardNames.contains(name)) return null;
  return NAMED_ENTITIES[name];
}

/// The numeric character reference end state's replacement table for
/// code points 0x80..0x9F (index = code point - 0x80; 0 = no replacement).
const List<int> _c1Replacements = [
  0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0, //
  0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178,
];

/// Applies the "numeric character reference end state" to [value]
/// (already clamped to at most 0x110000 by the caller).
int numericCharacterReferenceValue(int value) {
  if (value == 0 || value > 0x10FFFF) return 0xFFFD;
  if (value >= 0xD800 && value <= 0xDFFF) return 0xFFFD;
  if (value >= 0x80 && value <= 0x9F) {
    final r = _c1Replacements[value - 0x80];
    if (r != 0) return r;
  }
  return value;
}
