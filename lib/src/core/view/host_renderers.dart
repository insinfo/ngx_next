// The renderers given to host bindings instead of the renderer of their
// view:
// * on `<ng-container>` and `<ng-template>`, whose host is a comment node,
//   [ContainerHostRenderer];
// * on elements whose classes or styles are bound by several sources,
//   a [StylingLayer] of the [ElementStyling] of the element.
import '../../common/util/console.dart' show consoleError;
import '../hydration/delegating_renderer.dart' show DelegatingRenderer;
import '../render/renderer.dart' show Renderer, RendererStyleFlags;
import 'bindings.dart' show classNames, parseStyle, setStyleProperty;
import 'view.dart' show ngDevModeEnabled;

abstract base class HostRenderer extends DelegatingRenderer {
  HostRenderer(super.delegate);

  /// Whether the static part of the host was applied (the first writes of
  /// host bindings are its static classes, styles and attributes).
  bool created = false;
}

/// The host is a comment node, where Angular skips static host attributes,
/// classes and styles, reports property bindings and rejects attribute
/// bindings (`setupStaticAttributes`, `updateStyling`, `setDomProperty` and
/// `elementAttributeInternal` of render3/instructions).
final class ContainerHostRenderer extends HostRenderer {
  ContainerHostRenderer(super.delegate, this.tagName);

  /// `ng-container` or `ng-template`.
  final String tagName;

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) {
    if (created) _rejectAttribute(name);
  }

  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) {
    if (created) _rejectAttribute(name);
  }

  @override
  void removeAttribute(Object el, String name, [String? namespace]) {
    if (created) _rejectAttribute(name);
  }

  static Never _rejectAttribute(String name) => throw StateError('Attempted to set attribute `$name` on a container '
      'node. Host bindings are not valid on ng-container or ng-template.');

  @override
  void setProperty(Object el, String name, Object? value) {
    if (ngDevModeEnabled) {
      consoleError("NG0303: Can't bind to '$name' since it isn't a known property of '$tagName'.");
    }
  }

  @override
  void addClass(Object el, String name) {}
  @override
  void removeClass(Object el, String name) {}
  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) {}
  @override
  void removeStyle(Object el, String style, [int flags = 0]) {}
}

/// The classes and styles of an element bound by several sources: its
/// template and the host bindings of its directives. Port of the priority
/// order of Angular's styling (render3/styling/tstyling.ts and
/// `findStylingValue`):
///
/// * the template wins over the directives, a directive over those before it
///   and over the component;
/// * a source without a value for a class or style (a map without its key)
///   leaves it to the next one, and the static values come last; `false`
///   and `null` are values, which remove the class or style.
///
/// The compiler creates it for the elements where two sources may bind the
/// same class or style; the others write to the DOM directly.
final class ElementStyling {
  ElementStyling(Renderer renderer, this._element, String staticClasses, String staticStyles)
      : _staticClasses = classNames(staticClasses).toSet(),
        _staticStyles = parseStyle(staticStyles) {
    template = StylingLayer._(this, renderer)..created = true;
    _classes.addAll(_staticClasses);
    _staticStyles.forEach((name, value) => _styles[name] = (value, null));
  }

  final Object _element;

  /// The layer of the template bindings.
  late final StylingLayer template;

  /// The layers of the host bindings, the lowest priority first.
  final List<StylingLayer> _hosts = [];

  /// The static classes of the template and the hosts.
  final Set<String> _staticClasses;

  /// The static styles of the template, which win over those of the hosts.
  final Map<String, String> _staticStyles;
  final Map<String, _Style> _hostStaticStyles = {};

  /// What the element has.
  final Set<String> _classes = {};
  final Map<String, _Style> _styles = {};

  /// Adds the layer of the next host bindings, writing through [renderer].
  StylingLayer addHost(Renderer renderer) {
    final layer = StylingLayer._(this, renderer);
    _hosts.add(layer);
    return layer;
  }

  void _updateClass(StylingLayer source, String name) {
    var value = template._classes[name];
    for (var i = _hosts.length - 1; value == null && i >= 0; i--) {
      value = _hosts[i]._classes[name];
    }
    value ??= _staticClasses.contains(name);
    if (value) {
      if (_classes.add(name)) source.delegate.addClass(_element, name);
    } else if (_classes.remove(name)) {
      source.delegate.removeClass(_element, name);
    }
  }

  void _updateStyle(StylingLayer source, String name, int flags) {
    var value = template._styles[name];
    for (var i = _hosts.length - 1; value == null && i >= 0; i--) {
      value = _hosts[i]._styles[name];
    }
    if (value == null) {
      final fixed = _staticStyles[name];
      value = fixed != null ? (fixed, null) : _hostStaticStyles[name];
    }
    final text = value?.$1;
    if (text == null) {
      if (_styles.remove(name) != null) source.delegate.removeStyle(_element, name, flags);
    } else if (_styles[name] != value) {
      _styles[name] = value!;
      final valueFlags = value.$2;
      if (valueFlags == null) {
        setStyleProperty(source.delegate, _element, name, text);
      } else {
        source.delegate.setStyle(_element, name, text, valueFlags);
      }
    }
  }
}

/// A style value (null removes the style) and its [RendererStyleFlags]; null
/// flags for the text of a static style, not parsed yet.
typedef _Style = (String?, int?);

/// The classes and styles bound by one source of an [ElementStyling].
final class StylingLayer extends HostRenderer {
  StylingLayer._(this._styling, super.delegate);

  final ElementStyling _styling;
  final Map<String, bool> _classes = {};
  final Map<String, _Style> _styles = {};

  @override
  void addClass(Object el, String name) {
    if (created) {
      _classes[name] = true;
    } else {
      _styling._staticClasses.add(name);
    }
    _styling._updateClass(this, name);
  }

  @override
  void removeClass(Object el, String name) {
    _classes[name] = false;
    _styling._updateClass(this, name);
  }

  /// This source has no value for the class anymore.
  void unsetClass(String name) {
    if (_classes.remove(name) != null) _styling._updateClass(this, name);
  }

  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) {
    (created ? _styles : _styling._hostStaticStyles)[style] = (value, flags);
    _styling._updateStyle(this, style, flags);
  }

  @override
  void removeStyle(Object el, String style, [int flags = 0]) {
    _styles[style] = (null, flags);
    _styling._updateStyle(this, style, flags);
  }

  /// This source has no value for the style anymore.
  void unsetStyle(String name) {
    final previous = _styles.remove(name);
    if (previous != null) _styling._updateStyle(this, name, previous.$2 ?? 0);
  }
}
