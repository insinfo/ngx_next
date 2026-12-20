// Ported from esbuild v0.28.2 `internal/compat/css_table.go` (generated there
// from caniuse and MDN data) and `internal/compat/compat.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

import 'decl_table.dart';

/// A browser engine of esbuild's `target`.
enum CssEngine { chrome, edge, firefox, ie, ios, opera, safari }

/// Bits of the CSS features that are converted for browsers without them.
abstract final class CssFeature {
  static const int colorFunctions = 1 << 0;
  static const int gradientDoublePosition = 1 << 1;
  static const int gradientInterpolation = 1 << 2;
  static const int gradientMidpoints = 1 << 3;
  static const int hwb = 1 << 4;
  static const int hexRgba = 1 << 5;
  static const int insetProperty = 1 << 6;
  static const int isPseudoClass = 1 << 7;
  static const int mediaRange = 1 << 8;
  static const int modernRgbHsl = 1 << 9;
  static const int nesting = 1 << 10;
  static const int rebeccaPurple = 1 << 11;
  static const int all = (1 << 12) - 1;
}

/// Bits of the vendor prefixes.
abstract final class CssPrefix {
  static const int khtml = 1 << 0;
  static const int moz = 1 << 1;
  static const int ms = 1 << 2;
  static const int o = 1 << 3;
  static const int webkit = 1 << 4;
}

typedef _V = (int, int, int);

/// The first version of each engine with each feature. Engines that are not
/// listed never had it.
const Map<int, Map<CssEngine, _V>> _cssTable = {
  CssFeature.colorFunctions: {
    CssEngine.chrome: (111, 0, 0),
    CssEngine.edge: (111, 0, 0),
    CssEngine.firefox: (113, 0, 0),
    CssEngine.ios: (15, 4, 0),
    CssEngine.opera: (97, 0, 0),
    CssEngine.safari: (15, 4, 0),
  },
  CssFeature.gradientDoublePosition: {
    CssEngine.chrome: (72, 0, 0),
    CssEngine.edge: (79, 0, 0),
    CssEngine.firefox: (83, 0, 0),
    CssEngine.ios: (12, 2, 0),
    CssEngine.opera: (60, 0, 0),
    CssEngine.safari: (12, 1, 0),
  },
  CssFeature.gradientInterpolation: {
    CssEngine.chrome: (111, 0, 0),
    CssEngine.edge: (111, 0, 0),
    CssEngine.firefox: (137, 0, 0),
    CssEngine.ios: (16, 2, 0),
    CssEngine.opera: (97, 0, 0),
    CssEngine.safari: (16, 2, 0),
  },
  CssFeature.gradientMidpoints: {
    CssEngine.chrome: (40, 0, 0),
    CssEngine.edge: (79, 0, 0),
    CssEngine.firefox: (36, 0, 0),
    CssEngine.ios: (7, 0, 0),
    CssEngine.opera: (27, 0, 0),
    CssEngine.safari: (7, 0, 0),
  },
  CssFeature.hwb: {
    CssEngine.chrome: (101, 0, 0),
    CssEngine.edge: (101, 0, 0),
    CssEngine.firefox: (96, 0, 0),
    CssEngine.ios: (15, 0, 0),
    CssEngine.opera: (87, 0, 0),
    CssEngine.safari: (15, 0, 0),
  },
  CssFeature.hexRgba: {
    CssEngine.chrome: (62, 0, 0),
    CssEngine.edge: (79, 0, 0),
    CssEngine.firefox: (49, 0, 0),
    CssEngine.ios: (9, 3, 0),
    CssEngine.opera: (49, 0, 0),
    CssEngine.safari: (10, 0, 0),
  },
  CssFeature.insetProperty: {
    CssEngine.chrome: (87, 0, 0),
    CssEngine.edge: (87, 0, 0),
    CssEngine.firefox: (66, 0, 0),
    CssEngine.ios: (14, 5, 0),
    CssEngine.opera: (73, 0, 0),
    CssEngine.safari: (14, 1, 0),
  },
  CssFeature.isPseudoClass: {
    CssEngine.chrome: (88, 0, 0),
    CssEngine.edge: (88, 0, 0),
    CssEngine.firefox: (78, 0, 0),
    CssEngine.ios: (14, 0, 0),
    CssEngine.opera: (75, 0, 0),
    CssEngine.safari: (14, 0, 0),
  },
  CssFeature.mediaRange: {
    CssEngine.chrome: (104, 0, 0),
    CssEngine.edge: (104, 0, 0),
    CssEngine.firefox: (63, 0, 0),
    CssEngine.ios: (16, 4, 0),
    CssEngine.opera: (91, 0, 0),
    CssEngine.safari: (16, 4, 0),
  },
  CssFeature.modernRgbHsl: {
    CssEngine.chrome: (66, 0, 0),
    CssEngine.edge: (79, 0, 0),
    CssEngine.firefox: (52, 0, 0),
    CssEngine.ios: (12, 2, 0),
    CssEngine.opera: (53, 0, 0),
    CssEngine.safari: (12, 1, 0),
  },
  CssFeature.nesting: {
    CssEngine.chrome: (120, 0, 0),
    CssEngine.edge: (120, 0, 0),
    CssEngine.firefox: (117, 0, 0),
    CssEngine.ios: (17, 2, 0),
    CssEngine.opera: (106, 0, 0),
    CssEngine.safari: (17, 2, 0),
  },
  CssFeature.rebeccaPurple: {
    CssEngine.chrome: (38, 0, 0),
    CssEngine.edge: (12, 0, 0),
    CssEngine.firefox: (33, 0, 0),
    CssEngine.ie: (11, 0, 0),
    CssEngine.ios: (8, 0, 0),
    CssEngine.opera: (25, 0, 0),
    CssEngine.safari: (9, 0, 0),
  },
};

/// The prefixes that each property needs in the versions of an engine before
/// the given one (null: in every version).
const Map<int, List<(CssEngine, int, _V?)>> _cssPrefixTable = {
  D.appearance: [
    (CssEngine.chrome, CssPrefix.webkit, (84, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (84, 0, 0)),
    (CssEngine.firefox, CssPrefix.moz, (80, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (73, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.backdropFilter: [
    (CssEngine.ios, CssPrefix.webkit, (18, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (18, 0, 0)),
  ],
  D.backgroundClip: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.ms, (15, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (5, 0, 0)),
  ],
  D.boxDecorationBreak: [
    (CssEngine.chrome, CssPrefix.webkit, (130, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (130, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (116, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.clipPath: [
    (CssEngine.chrome, CssPrefix.webkit, (55, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (13, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (42, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (13, 1, 0)),
  ],
  D.fontKerning: [
    (CssEngine.chrome, CssPrefix.webkit, (33, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (12, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (20, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (9, 1, 0)),
  ],
  D.height: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.firefox, CssPrefix.webkit, null),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.hyphens: [
    (CssEngine.edge, CssPrefix.ms, (79, 0, 0)),
    (CssEngine.firefox, CssPrefix.moz, (43, 0, 0)),
    (CssEngine.ie, CssPrefix.ms, null),
    (CssEngine.ios, CssPrefix.webkit, (17, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (17, 0, 0)),
  ],
  D.initialLetter: [
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.mask: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskComposite: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskImage: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, null),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskOrigin: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskPosition: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskRepeat: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maskSize: [
    (CssEngine.chrome, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (120, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (15, 4, 0)),
    (CssEngine.opera, CssPrefix.webkit, (106, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.maxHeight: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.maxWidth: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.minHeight: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.minWidth: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.position: [
    (CssEngine.ios, CssPrefix.webkit, (13, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, (13, 0, 0)),
  ],
  D.printColorAdjust: [
    (CssEngine.chrome, CssPrefix.webkit, null),
    (CssEngine.edge, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, null),
    (CssEngine.safari, CssPrefix.webkit, (15, 4, 0)),
  ],
  D.tabSize: [
    (CssEngine.firefox, CssPrefix.moz, (91, 0, 0)),
    (CssEngine.opera, CssPrefix.o, (15, 0, 0)),
  ],
  D.textDecorationColor: [
    (CssEngine.firefox, CssPrefix.moz, (36, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (12, 2, 0)),
    (CssEngine.safari, CssPrefix.webkit, (12, 1, 0)),
  ],
  D.textDecorationLine: [
    (CssEngine.firefox, CssPrefix.moz, (36, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, (12, 2, 0)),
    (CssEngine.safari, CssPrefix.webkit, (12, 1, 0)),
  ],
  D.textDecorationSkip: [
    (CssEngine.ios, CssPrefix.webkit, (12, 2, 0)),
    (CssEngine.safari, CssPrefix.webkit, (12, 1, 0)),
  ],
  D.textEmphasisColor: [
    (CssEngine.chrome, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (85, 0, 0)),
  ],
  D.textEmphasisPosition: [
    (CssEngine.chrome, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (85, 0, 0)),
  ],
  D.textEmphasisStyle: [
    (CssEngine.chrome, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (99, 0, 0)),
    (CssEngine.opera, CssPrefix.webkit, (85, 0, 0)),
  ],
  D.textOrientation: [
    (CssEngine.safari, CssPrefix.webkit, (14, 0, 0)),
  ],
  D.textSizeAdjust: [
    (CssEngine.edge, CssPrefix.ms, (79, 0, 0)),
    (CssEngine.ios, CssPrefix.webkit, null),
  ],
  D.userSelect: [
    (CssEngine.chrome, CssPrefix.webkit, (54, 0, 0)),
    (CssEngine.edge, CssPrefix.ms, (79, 0, 0)),
    (CssEngine.firefox, CssPrefix.moz, (69, 0, 0)),
    (CssEngine.ie, CssPrefix.ms, null),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (41, 0, 0)),
    (CssEngine.safari, CssPrefix.khtml, (3, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
  D.width: [
    (CssEngine.chrome, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.edge, CssPrefix.webkit, (138, 0, 0)),
    (CssEngine.firefox, CssPrefix.webkit, null),
    (CssEngine.ios, CssPrefix.webkit, null),
    (CssEngine.opera, CssPrefix.webkit, (122, 0, 0)),
    (CssEngine.safari, CssPrefix.webkit, null),
  ],
};

/// Whether [a] is after [b].
bool _isAfter(_V a, _V b) {
  if (a.$1 != b.$1) return a.$1 > b.$1;
  if (a.$2 != b.$2) return a.$2 > b.$2;
  return a.$3 > b.$3;
}

/// The browsers a stylesheet is for (esbuild's `target`): the oldest version
/// of each engine.
final class CssTargets {
  CssTargets(Map<CssEngine, (int, int, int)> versions)
      : this._(
            {
              for (final engine in CssEngine.values)
                if (versions[engine] case final version?) engine: version,
            });

  CssTargets._(this.versions)
      : unsupportedFeatures = _unsupportedFeatures(versions),
        prefixes = _prefixes(versions);

  final Map<CssEngine, (int, int, int)> versions;

  /// The [CssFeature]s that at least one of the browsers does not have
  /// (esbuild `UnsupportedCSSFeatures`).
  final int unsupportedFeatures;

  /// The [CssPrefix]es of each property ([D]) that some of the browsers need
  /// (esbuild `CSSPrefixData`).
  final Map<int, int> prefixes;

  static int _unsupportedFeatures(Map<CssEngine, _V> versions) {
    var unsupported = 0;
    _cssTable.forEach((feature, engines) {
      versions.forEach((engine, version) {
        final start = engines[engine];
        if (start == null || _isAfter(start, version)) unsupported |= feature;
      });
    });
    return unsupported;
  }

  static Map<int, int> _prefixes(Map<CssEngine, _V> versions) {
    final entries = <int, int>{};
    _cssPrefixTable.forEach((property, items) {
      var prefixes = 0;
      for (final (engine, prefix, withoutPrefix) in items) {
        final version = versions[engine];
        if (version != null && (withoutPrefix == null || _isAfter(withoutPrefix, version))) prefixes |= prefix;
      }
      if (prefixes != 0) entries[property] = prefixes;
    });
    return entries;
  }

  /// Like `chrome111, safari16.4` (esbuild's `target`).
  @override
  String toString() => [
        for (final MapEntry(key: engine, value: (major, minor, patch)) in versions.entries)
          '${engine.name}$major${minor != 0 || patch != 0 ? '.$minor' : ''}${patch != 0 ? '.$patch' : ''}',
      ].join(', ');
}
