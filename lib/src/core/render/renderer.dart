// Ported from angular/packages/core/src/render/api.ts (Renderer2) and
// api_flags.ts. Nodes are opaque `Object`s so the same generated code drives
// the browser DOM (package:web) and the server DOM (platform/server/dom.dart).
import '../debug/debug_node.dart' show DebugNodeAdapter;
import '../hydration/dom.dart' show HydrationDom;
import '../hydration/hooks.dart' show HydrationHooks;
import '../di/injector.dart' show InjectionToken, Injector;
import '../metadata.dart' show ViewEncapsulation;
import '../../common/errors.dart' show RuntimeError;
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

  /// The legacy animation triggers of the component (Angular's
  /// `RendererType2.data['animation']`), registered with the animation
  /// engine by the animation renderer factory; null when the component
  /// declares no `animations` (then its renderer does not animate).
  List<Object>? get animations;
}

/// The platform renderer of an application (Angular's `DomRendererFactory2`
/// token): the renderer `createApplicationRef` was given, which animation
/// renderer factories (`provideAnimations()`) wrap. The application renderer
/// is resolved from the [Renderer] token, so providers can replace it.
const InjectionToken<Renderer> PLATFORM_RENDERER = InjectionToken<Renderer>('PlatformRenderer');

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
  /// Inserts [newChild] into [parent] before [refChild] (appends when null).
  /// [isMove] is true when the node is (re)attached as a root node of a view
  /// inserted in a container, which animation renderers treat as entering
  /// (Angular's `Renderer2.insertBefore(..., isMove)`).
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]);

  /// Removes [oldChild] from the DOM. [requireSynchronousElementRemoval] is
  /// set when `animate.leave` animations already ran for the node, so an
  /// animation renderer must remove it right away instead of running its own
  /// leave animations.
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]);

  /// Finds the root element of the application (or bootstraps into [selectorOrNode]).
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false});

  Object? parentNode(Object node);

  /// The namespace prefix (see [namespaceUris]) of the elements created
  /// inside [parent]: `'svg'`, `'math'`, or null for HTML. The content of an
  /// SVG `foreignObject` is HTML.
  String? childNamespace(Object parent) => null;
  Object? nextSibling(Object node);

  void setAttribute(Object el, String name, String value, [String? namespace]);

  /// [setAttribute] with a [value] that may be a Trusted Types object
  /// (`TrustedHTML`, `TrustedScript` or `TrustedScriptURL`), which the browser
  /// needs as it is when it enforces them. Others are converted to a string.
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      setAttribute(el, name, value.toString(), namespace);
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
  /// `'document'`, `'body'`), with the given [options]. Returns a function that
  /// removes the listener.
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]);

  /// Listens to the legacy animation event [eventName] (`@trigger.phase`,
  /// `@@id:event` for `AnimationBuilder` players) of [target]. Only the
  /// animation renderers installed by `provideAnimations()` /
  /// `provideNoopAnimations()` support them; others throw NG05105 (Angular
  /// routes them through `Renderer2.listen`, ngx through this typed method
  /// since the event is an `AnimationEvent`, not a DOM event).
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) {
    throw syntheticPropError(eventName, 'listener');
  }

  /// Removes all children of [el].
  void clearChildren(Object el);

  /// Called when a rendering pass begins/ends (Angular `begin()/end()`).
  void begin() {}
  void end() {}

  /// Completes when the renderer has no pending rendering work, such as
  /// running animations (Angular's `RendererFactory2.whenRenderingDone`).
  Future<void> whenRenderingDone() => Future<void>.value();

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

  /// Called before [createRenderer] when the definition of the component
  /// [componentId] hosted by [hostElement] was replaced, after its renderer
  /// was destroyed (Angular's `componentReplaced`, hot module replacement):
  /// forgets what is cached for the component, and empties the shadow root
  /// of [hostElement], used again by the next renderer.
  void componentReplaced(Object hostElement, String componentId) {}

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

/// Options of `Renderer.listen`, as those of the DOM's `addEventListener`.
/// They only have an effect in the browser, except [once].
class ListenerOptions {
  const ListenerOptions({this.capture, this.once, this.passive});

  /// Handles the event before it reaches the target.
  final bool? capture;

  /// Removes the listener after its first event.
  final bool? once;

  /// The listener does not prevent the default action. Browsers have their own
  /// default for touch and wheel events.
  final bool? passive;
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
  /// Focuses the element, with the `FocusOptions` of the DOM.
  void focus({bool preventScroll = false, bool? focusVisible});
  void blur();
  void click();

  /// Selects the text of an input/textarea.
  void select();
  void scrollIntoView();
}

/// Angular's `checkNoSyntheticProp`: renderers without animation support
/// reject synthetic (`@`-prefixed) properties and listeners (NG05105).
void checkNoSyntheticProp(String name, String nameKind) {
  if (name.isNotEmpty && name.codeUnitAt(0) == 0x40) throw syntheticPropError(name, nameKind);
}

/// The NG05105 error of [checkNoSyntheticProp].
RuntimeError syntheticPropError(String name, String nameKind) => RuntimeError(
        5105,
        'Unexpected synthetic $nameKind $name found. Please make sure that:\n'
        '  - Make sure `provideAnimationsAsync()`, `provideAnimations()` or `provideNoopAnimations()` call was added '
        'to a list of providers used to bootstrap an application.\n'
        '  - There is a corresponding animation configuration named `$name` defined in the `animations` field of '
        'the `@Component` decorator (see https://angular.dev/api/core/Component#animations).');
