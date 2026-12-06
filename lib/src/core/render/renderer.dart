// Ported from angular/packages/core/src/render/api.ts (Renderer2) and
// api_flags.ts. Nodes are opaque `Object`s so the same generated code drives
// the browser DOM (package:web) and the server DOM (platform/server/dom.dart).
import '../debug/debug_node.dart' show DebugNodeAdapter;
import '../hydration/dom.dart' show HydrationDom;
import '../hydration/hooks.dart' show HydrationHooks;
import '../di/injector.dart' show Injector;
import '../metadata.dart' show ViewEncapsulation;
import 'shared_styles_host.dart' show StyleDom;

/// Flags for style operations (Angular's `RendererStyleFlags2`).
abstract final class RendererStyleFlags {
  static const int important = 1;
  static const int dashCase = 2;
}

const Map<String, String> namespaceUris = {
  'svg': 'http://www.w3.org/2000/svg',
  'xhtml': 'http://www.w3.org/1999/xhtml',
  'xlink': 'http://www.w3.org/1999/xlink',
  'xml': 'http://www.w3.org/XML/1998/namespace',
  'xmlns': 'http://www.w3.org/2000/xmlns/',
  'math': 'http://www.w3.org/1998/Math/MathML',
};

/// What a renderer factory needs to know about a component to render its
/// view (Angular's `RendererType2`). Implemented by `ComponentDef`.
abstract interface class RendererType {
  /// The component id (`c<hash>`), unique per component type.
  String get id;
  ViewEncapsulation get encapsulation;

  /// The component styles, compiled for [encapsulation]: with emulated
  /// encapsulation they are scoped with the `%COMP%` placeholder, replaced at
  /// runtime by `<appId>-<id>`. CSS variables carry the `%NS%` namespace
  /// placeholder.
  List<String> get styles;

  /// URLs of the component's external runtime stylesheets, with the
  /// encapsulation id as `ngcomp` search parameter (Angular's
  /// `ComponentDef.getExternalStyles`, set by `ɵɵExternalStylesFeature`), or
  /// null when it has none.
  List<String>? getExternalStyles([String? encapsulationId]);
}

/// Renderer used by compiled views. Mirrors Angular's `Renderer2`.
///
/// The renderer an application is created with is also its renderer factory
/// (Angular's `RendererFactory2`): [createRenderer] returns the renderer of a
/// component's view, which applies the component's view encapsulation and
/// tracks the usage of its styles.
abstract class Renderer {
  /// The document node (used by SEO services: Title/Meta).
  Object get document;

  Object createElement(String name, [String? namespace]);
  Object createComment(String value);
  Object createText(String value);

  void appendChild(Object parent, Object newChild);
  void insertBefore(Object parent, Object newChild, Object? refChild);
  void removeChild(Object? parent, Object oldChild);

  /// Finds the root element of the application (or bootstraps into [selectorOrNode]).
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false});

  Object? parentNode(Object node);
  Object? nextSibling(Object node);

  void setAttribute(Object el, String name, String value, [String? namespace]);
  void removeAttribute(Object el, String name, [String? namespace]);
  void addClass(Object el, String name);
  void removeClass(Object el, String name);
  void setStyle(Object el, String style, String value, [int flags = 0]);
  void removeStyle(Object el, String style, [int flags = 0]);

  /// Sets a DOM property (e.g. `value`, `checked`, `innerHTML`).
  void setProperty(Object el, String name, Object? value);

  /// Sets the text of a text or comment node.
  void setValue(Object node, String value);

  /// Listens to [eventName] on [target] (an element, or `'window'`,
  /// `'document'`, `'body'`). Returns a function that removes the listener.
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback);

  /// Removes all children of [el].
  void clearChildren(Object el);

  /// Called when a rendering pass begins/ends (Angular `begin()/end()`).
  void begin() {}
  void end() {}

  // ----- renderer factory (Angular's `RendererFactory2`) -----

  /// Returns the renderer for the view of a component of [type] hosted by
  /// [hostElement] (Angular's `RendererFactory2.createRenderer`), or the
  /// default renderer when either is null.
  ///
  /// Renderers of emulated components add the component's `_ngcontent-*`
  /// attribute to the elements they create, and the factory adds its
  /// `_nghost-*` attribute to [hostElement]. Shadow DOM components get a
  /// renderer that renders into a shadow root of [hostElement]. Each call
  /// adds a usage of the component's styles, released by [destroy].
  Renderer createRenderer(Object? hostElement, RendererType? type) => this;

  /// Called when the view of the component this renderer was created for
  /// (by [createRenderer]) is destroyed (Angular's `Renderer2.destroy`): it
  /// releases the component's styles usage, or the shadow root's styles.
  void destroy() {}

  /// Makes the style host of [hostElement] receive the component styles of
  /// the application: the document head, or the shadow root [hostElement] is
  /// in. Called for components created outside a template (bootstrapped, or
  /// created with `ViewContainerRef.createComponent`), as in Angular's
  /// `ComponentFactory.create`.
  void addStyleHost(Object hostElement) {}

  /// Binds this renderer factory to the environment [injector] of the
  /// application, from which it reads `APP_ID`, `CSP_NONCE`, `PLATFORM_ID`,
  /// `REMOVE_STYLES_ON_COMPONENT_DESTROY`, `CSS_VAR_NAMESPACE` and the
  /// `SharedStylesHost` (Angular injects them into `DomRendererFactory2`).
  /// Called by `createApplicationRef`.
  void attachApplication(Injector injector) {}

  /// Low-level DOM access for the component styles machinery
  /// (`SharedStylesHost`), or null when the platform does not render styles.
  StyleDom? get styleDom => null;

  /// A typed handle to [element], the value of a template reference to a
  /// plain element (`<input #box>` → `box.value`, `box.focus()`).
  ElementHandle elementHandle(Object element);

  /// Node access for the dev-mode debug utilities (`getComponent`,
  /// DevTools...). Null when the platform does not support them.
  DebugNodeAdapter? get debugNodeAdapter => null;

  /// DOM navigation used by hydration, or null when the platform does not
  /// support hydration.
  HydrationDom? get hydrationDom => null;

  /// The hydration runtime of the application, installed by
  /// `provideClientHydration()` on the renderer factory (shared by the
  /// renderers it creates). Null otherwise: views are then created without
  /// any hydration bookkeeping.
  HydrationHooks? get hydration => null;
  set hydration(HydrationHooks? value) =>
      throw UnsupportedError('Hydration is not supported by $runtimeType');
}

/// Platform-neutral view of a DOM event, typed for use in templates as
/// `$event` (e.g. `(input)="name = $event.target.value"`).
/// The browser wraps `web.Event`; the server never dispatches events.
abstract class DomEvent {
  String get type;
  DomEventTarget? get target;
  DomEventTarget? get currentTarget;

  /// `KeyboardEvent.key`, or null for other events.
  String? get key;

  /// `KeyboardEvent.code`, or null for other events.
  String? get code;
  bool get altKey;
  bool get ctrlKey;
  bool get metaKey;
  bool get shiftKey;

  /// Mouse coordinates, when available.
  num? get clientX;
  num? get clientY;

  /// `MouseEvent.button` (0 main, 1 auxiliary, 2 secondary), or null for
  /// events that are not mouse events.
  int? get button;

  void preventDefault();
  void stopPropagation();
  bool get defaultPrevented;

  /// The underlying platform event (a `web.Event` in the browser).
  Object get native;
}

abstract class DomEventTarget {
  /// `value` of input/select/textarea elements (empty string otherwise).
  String get value;
  bool get checked;
  String? getAttribute(String name);

  /// The `value`s of the selected `<option>`s of a `<select>` element, in
  /// document order (`HTMLSelectElement.selectedOptions`, or the `selected`
  /// entries of `options`), or null when the target is not a `<select>`.
  /// Read by `SelectMultipleControlValueAccessor`.
  List<String>? get selectedOptionValues;

  /// The underlying platform node.
  Object get native;
}

/// Platform-neutral handle to an element, the static type of template
/// references to plain elements (Angular types them as the DOM element; Dart
/// templates go through this interface so the same compiled template runs in
/// the browser and on the server). [native] gives the platform node
/// (`web.Element` in the browser) for anything not covered here.
abstract class ElementHandle implements DomEventTarget {
  @override
  String get value;
  set value(String value);
  @override
  bool get checked;
  set checked(bool value);
  bool get disabled;
  set disabled(bool value);
  String get textContent;
  set textContent(String value);
  String get tagName;
  String get id;
  void setAttribute(String name, String value);
  void removeAttribute(String name);
  bool hasAttribute(String name);
  void focus();
  void blur();
  void click();

  /// Selects the text of an input/textarea.
  void select();
  void scrollIntoView();
}
