// Component ids, computed like Angular's `getComponentId`
// (angular/packages/core/src/render3/definition.ts) from the metadata of the
// component, with `parseSelectorToR3Selector` from compiler/src/core.ts.
//
// Angular hashes the runtime definition (selectors, ng-content selectors,
// host bindings, consts/vars/decls of the template, encapsulation, inputs,
// outputs, prototype member names, queries) on the client and on the
// server, so both compute the same id without relying on the class name
// (minified differently in each bundle). The ngx compiler computes the id
// once from the analogous metadata and emits it in the definition, so the
// server and client builds of a component always agree.
import '../directive_matching.dart' show CssSelector;
import 'metadata.dart';

/// Port of `SelectorFlags` (compiler/src/core.ts).
abstract final class _SelectorFlags {
  static const int not = 0x01;
  static const int attribute = 0x02;
  static const int element = 0x04;
  static const int clazz = 0x08;
}

List<Object> _simpleSelector(CssSelector selector) {
  final classes =
      selector.classNames.isNotEmpty ? <Object>[_SelectorFlags.clazz, ...selector.classNames] : const <Object>[];
  final element = selector.element;
  final elementName = element != null && element != '*' ? element : '';
  return [elementName, ...selector.attrs, ...classes];
}

List<Object> _negativeSelector(CssSelector selector) {
  final classes =
      selector.classNames.isNotEmpty ? <Object>[_SelectorFlags.clazz, ...selector.classNames] : const <Object>[];
  final element = selector.element;
  if (element != null && element.isNotEmpty) {
    return [_SelectorFlags.not | _SelectorFlags.element, element, ...selector.attrs, ...classes];
  } else if (selector.attrs.isNotEmpty) {
    return [_SelectorFlags.not | _SelectorFlags.attribute, ...selector.attrs, ...classes];
  }
  return selector.classNames.isNotEmpty
      ? [_SelectorFlags.not | _SelectorFlags.clazz, ...selector.classNames]
      : const <Object>[];
}

/// Port of `parseSelectorToR3Selector` (see [CssSelector.parse] for
/// [angularDart]).
List<List<Object>> parseSelectorToR3Selector(String? selector, {bool angularDart = false}) {
  if (selector == null || selector.isEmpty) return const [];
  return [
    for (final s in CssSelector.parse(selector, angularDart: angularDart))
      [
        ..._simpleSelector(s),
        for (final not in s.notSelectors) ..._negativeSelector(not),
      ],
  ];
}

/// JS `String(value)` of the hashed values (arrays join their items with
/// commas, null becomes the empty string).
String _jsString(Object? value) {
  if (value == null) return '';
  if (value is List) return value.map(_jsString).join(',');
  return value.toString();
}

/// JS `JSON.stringify` of a string map.
String _jsonOf(Map<String, String> map) =>
    '{${map.entries.map((e) => '${_jsonString(e.key)}:${_jsonString(e.value)}').join(',')}}';

String _jsonString(String s) {
  final b = StringBuffer('"');
  for (final c in s.codeUnits) {
    switch (c) {
      case 0x22:
        b.write(r'\"');
      case 0x5C:
        b.write(r'\\');
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      default:
        if (c < 0x20) {
          b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
        } else {
          b.writeCharCode(c);
        }
    }
  }
  b.write('"');
  return b.toString();
}

/// Angular's numeric `ViewEncapsulation`.
int _encapsulationCode(Encapsulation e) => switch (e) {
      Encapsulation.emulated => 0,
      Encapsulation.none => 2,
      Encapsulation.shadowDom => 3,
      Encapsulation.experimentalIsolatedShadowDom => 4,
    };

/// The id of component [m]: `c` followed by the positive 32-bit hash
/// (`Math.imul(31, hash) + charCode`) of its hashed metadata joined with
/// `|`, as in `getComponentId`.
///
/// The template source stands for Angular's `consts`/`vars`/`decls` and
/// `ngContentSelectors` (derived from the template), the class members for
/// the prototype property names.
///
/// [classIdentity] (the class name and the path of its library) is also
/// hashed for AngularDart-dialect components: AngularDart scoped the styles
/// of each component class separately, so components with the same
/// metadata (tests declare many `selector: 'test'` hosts) must not share an
/// id.
String computeComponentId(ComponentMeta m, {String? classIdentity}) {
  final prototypeNames = <String>[
    'constructor',
    for (final method in m.classInfo.methods)
      if (!method.isStatic) method.name,
  ];
  final hashSelectors = <Object?>[
    parseSelectorToR3Selector(m.selector, angularDart: m.isCompat),
    m.template ?? m.templateUrl,
    m.host.properties.length,
    [
      for (final e in m.host.attributes.entries) ...[e.key, e.value],
    ],
    _encapsulationCode(m.encapsulation),
    true, // standalone
    m.exportAs.isEmpty ? null : m.exportAs,
    _jsonOf({for (final i in m.inputs) i.bindingPropertyName: i.classPropertyName}),
    _jsonOf({for (final o in m.outputs) o.bindingPropertyName: o.classPropertyName}),
    prototypeNames,
    m.contentQueries.isNotEmpty,
    m.viewQueries.isNotEmpty,
    if (classIdentity != null) classIdentity,
  ];
  var hash = 0;
  // `for (const char of string)` iterates code points; `charCodeAt(0)` is
  // the first UTF-16 unit of each.
  for (final rune in hashSelectors.map(_jsString).join('|').runes) {
    final c = rune > 0xFFFF ? 0xD800 + ((rune - 0x10000) >> 10) : rune;
    hash = (31 * hash + c).toSigned(32);
  }
  // Force a positive number (2147483647 = Integer.MAX_VALUE).
  hash += 2147483647 + 1;
  return 'c$hash';
}
