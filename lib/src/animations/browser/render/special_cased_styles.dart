// Port of angular/packages/animations/browser/src/render/special_cased_styles.ts.
import '../../animation_metadata.dart';
import '../util.dart';
import 'animation_dom.dart';

/// Returns an instance of [SpecialCasedStyles] if and when any special (non
/// animateable) styles are detected.
///
/// In CSS there exist properties that cannot be animated within a keyframe
/// animation (whether it be via CSS keyframes or web-animations) and the
/// animation implementation will ignore them. This function is designed to
/// detect those special cased styles and return a container that will be
/// executed at the start and end of the animation.
///
/// [styles] is a [StyleDataMap] or a `List<StyleDataMap>`. Returns null when
/// no special styles are detected.
SpecialCasedStyles? packageNonAnimatableStyles(AnimationDom dom, Object element, Object styles) {
  StyleDataMap? startStyles;
  StyleDataMap? endStyles;
  if (styles is List) {
    if (styles.isNotEmpty) {
      startStyles = _filterNonAnimatableStyles(styles[0] as StyleDataMap);
      if (styles.length > 1) {
        endStyles = _filterNonAnimatableStyles(styles[styles.length - 1] as StyleDataMap);
      }
    }
  } else if (styles is Map) {
    startStyles = _filterNonAnimatableStyles(styles as StyleDataMap);
  }

  return startStyles != null || endStyles != null ? SpecialCasedStyles(dom, element, startStyles, endStyles) : null;
}

/// Designed to be executed during a keyframe-based animation to apply any
/// special-cased styles.
///
/// When started (when the `start()` method is run) then the provided
/// `startStyles` will be applied. When finished (when the `finish()` method
/// is called) the `endStyles` will be applied as well any any starting
/// styles. Finally when `destroy()` is called then all styles will be
/// removed.
class SpecialCasedStyles {
  SpecialCasedStyles(this._dom, this._element, this._startStyles, this._endStyles) {
    var initialStyles = _dom.getData(_element, initialStylesKey) as StyleDataMap?;
    if (initialStyles == null) {
      _dom.setData(_element, initialStylesKey, initialStyles = <String, Object>{});
    }
    _initialStyles = initialStyles;
  }

  /// Key of the per-element initial styles (Angular's static
  /// `initialStylesByElement` WeakMap) in [AnimationDom] data.
  static const String initialStylesKey = '__ngSpecialCasedInitialStyles';

  final AnimationDom _dom;
  final Object _element;
  final StyleDataMap? _startStyles;
  StyleDataMap? _endStyles;
  int _state = _SpecialCasedStylesState.pending;
  late final StyleDataMap _initialStyles;

  void start() {
    if (_state < _SpecialCasedStylesState.started) {
      final startStyles = _startStyles;
      if (startStyles != null) {
        setStyles(_dom, _element, startStyles, _initialStyles);
      }
      _state = _SpecialCasedStylesState.started;
    }
  }

  void finish() {
    start();
    if (_state < _SpecialCasedStylesState.finished) {
      setStyles(_dom, _element, _initialStyles);
      final endStyles = _endStyles;
      if (endStyles != null) {
        setStyles(_dom, _element, endStyles);
        _endStyles = null;
      }
      // Angular sets `Started` here (sic), so finish() runs again until
      // destroy().
      _state = _SpecialCasedStylesState.started;
    }
  }

  void destroy() {
    finish();
    if (_state < _SpecialCasedStylesState.destroyed) {
      _dom.setData(_element, initialStylesKey, null);
      final startStyles = _startStyles;
      if (startStyles != null) {
        eraseStyles(_dom, _element, startStyles);
        _endStyles = null;
      }
      final endStyles = _endStyles;
      if (endStyles != null) {
        eraseStyles(_dom, _element, endStyles);
        _endStyles = null;
      }
      setStyles(_dom, _element, _initialStyles);
      _state = _SpecialCasedStylesState.destroyed;
    }
  }
}

/// An enum of states reflective of what the status of `SpecialCasedStyles`
/// is.
///
/// Depending on how `SpecialCasedStyles` is interacted with, the start and
/// end styles may not be applied in the same way. This enum ensures that if
/// and when the ending styles are applied then the starting styles are
/// applied. It is also used to reflect what the current status of the
/// special cased styles are which helps prevent the starting/ending styles
/// not be applied twice. It is also used to cleanup the styles once
/// `SpecialCasedStyles` is destroyed.
abstract final class _SpecialCasedStylesState {
  static const int pending = 0;
  static const int started = 1;
  static const int finished = 2;
  static const int destroyed = 3;
}

StyleDataMap? _filterNonAnimatableStyles(StyleDataMap styles) {
  StyleDataMap? result;
  styles.forEach((prop, val) {
    if (_isNonAnimatableStyle(prop)) {
      (result ??= <String, Object>{})[prop] = val;
    }
  });
  return result;
}

bool _isNonAnimatableStyle(String prop) => prop == 'display' || prop == 'position';
