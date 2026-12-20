// Port of the platform-neutral part of
// angular/packages/platform-browser/src/dom/dom_renderer.ts:
// DomRendererFactory2 (renderer per component type, view encapsulation,
// styles usage), the style part of NoneEncapsulationDomRenderer /
// EmulatedEncapsulationDomRenderer2 / ShadowDomRenderer, the
// `REMOVE_STYLES_ON_COMPONENT_DESTROY` and `CSS_VAR_NAMESPACE` tokens,
// `provideCssVarNamespacing`, the `%COMP%` shim helpers and
// `addBaseHrefToCssSourceMap`; and of css_var_namespacer.ts.
//
// The platform renderers (browser: package:web, server: SSR DOM) subclass
// [DomRendererFactory] to create their renderer instances; everything else is
// shared, so both platforms encapsulate and manage styles identically.
//
// ignore_for_file: constant_identifier_names
import '../animation/longest_animation.dart' show allLeavingAnimations;
import '../application_ref.dart' show APP_ID, CSP_NONCE, PLATFORM_ID;
import '../di/injector.dart';
import '../hydration/hooks.dart' show HydrationHooks;
import '../metadata.dart' show ViewEncapsulation;
import '../tracing.dart' show TRACING_SERVICE, TracingService;
import '../view/view.dart' show ngDevModeEnabled;
import 'event_manager.dart' show EventManager;
import 'renderer.dart';
import 'shared_styles_host.dart';

/// Placeholder for the component id in emulated styles and attributes.
const String COMPONENT_VARIABLE = '%COMP%';

/// Attribute added to the host element of an emulated component.
const String HOST_ATTR = '_nghost-$COMPONENT_VARIABLE';

/// Attribute added to the elements of the template of an emulated component.
const String CONTENT_ATTR = '_ngcontent-$COMPONENT_VARIABLE';

/// Placeholder for the CSS variables namespace in compiled styles and style
/// property names (`--%NS%foo`).
const String CSS_VAR_NAMESPACE_PLACEHOLDER = '%NS%';

/// Whether the styles of destroyed components are removed from the DOM once
/// no component of their type remains (default: true).
const InjectionToken<bool> REMOVE_STYLES_ON_COMPONENT_DESTROY =
    InjectionToken<bool>('RemoveStylesOnCompDestroy', factory: _removeStylesOnComponentDestroyDefault);

bool _removeStylesOnComponentDestroyDefault() => true;

/// Prefix of the CSS variables of component styles and `[style.--x]`
/// bindings (compiled as `--%NS%x`). Typically set with
/// [provideCssVarNamespacing]. Not provided: variables are not namespaced.
const InjectionToken<String> CSS_VAR_NAMESPACE = InjectionToken<String>('CSS_VAR_NAMESPACE');

/// Namespaces the CSS variables of the application with [namespace]
/// (default: the `APP_ID`), followed by an underscore: `--foo` in component
/// styles becomes `--<namespace>_foo`. Variables written `--global--foo` are
/// not namespaced (they become `--foo`).
EnvironmentProviders provideCssVarNamespacing([String? namespace]) => EnvironmentProviders([
      FactoryProvider(CSS_VAR_NAMESPACE, () => '${namespace ?? inject<String>(APP_ID)}_'),
    ]);

/// Namespaces CSS variable names at runtime, for code reading or setting
/// variables the compiler namespaced in styles (Angular's
/// `CssVarNamespacer`). Provided in root.
class CssVarNamespacer {
  CssVarNamespacer() : _namespacePrefix = inject<String?>(CSS_VAR_NAMESPACE, optional: true) ?? '';

  final String _namespacePrefix;

  /// Prepends the namespace prefix to the CSS variable [name] (including
  /// its leading `--`). Returns [name] unchanged when no namespace is
  /// configured.
  String namespace(String name) {
    if (ngDevModeEnabled && !name.startsWith('--')) {
      throw ArgumentError("CSS variable names passed to `CssVarNamespacer` must start with '--', got: '$name'");
    }
    // Libraries always go through the namespacer, whether or not the
    // application namespaces its variables.
    if (_namespacePrefix.isEmpty) return name;
    return '--$_namespacePrefix${name.substring(2)}';
  }
}

bool _injectablesRegistered = false;

/// Registers the `providedIn: 'root'` services of the renderer layer
/// ([CssVarNamespacer]). Idempotent.
void ensureRendererInjectables() {
  if (_injectablesRegistered) return;
  _injectablesRegistered = true;
  registerInjectable(InjectableDef<CssVarNamespacer>(token: CssVarNamespacer, factory: CssVarNamespacer.new));
}

/// The `_ngcontent-<id>` attribute of a component.
String shimContentAttribute(String componentShortId) => CONTENT_ATTR.replaceAll(COMPONENT_VARIABLE, componentShortId);

/// The `_nghost-<id>` attribute of a component.
String shimHostAttribute(String componentShortId) => HOST_ATTR.replaceAll(COMPONENT_VARIABLE, componentShortId);

/// Replaces the `%COMP%` placeholder of compiled styles with [compId].
List<String> shimStylesContent(String compId, List<String> styles) =>
    [for (final s in styles) s.replaceAll(COMPONENT_VARIABLE, compId)];

List<String> _namespaceStyles(List<String> styles, String namespace) =>
    [for (final s in styles) s.replaceAll(CSS_VAR_NAMESPACE_PLACEHOLDER, namespace)];

/// Replaces the namespace placeholder of a CSS variable [style] name (only
/// names starting with `--` carry it), as `Renderer2.setStyle` does.
String namespaceStyleProperty(String style, String namespace) =>
    style.startsWith('--') ? style.replaceFirst(CSS_VAR_NAMESPACE_PLACEHOLDER, namespace) : style;

final RegExp _sourceMapUrlRe = RegExp(r'\/\*#\s*sourceMappingURL=([^\s*]+)\s*\*\/');
final RegExp _protocolRe = RegExp(r'^https?:');

/// Prepends [baseHref] to the relative `sourceMappingURL` of [styles]
/// (component stylesheets resolve source maps against the page URL, not the
/// base href). Inline (`data:`) and absolute maps are kept.
List<String> addBaseHrefToCssSourceMap(String baseHref, List<String> styles) {
  if (baseHref.isEmpty) return styles;
  final absoluteBaseHrefUrl = Uri.parse('http://localhost').resolve(baseHref);
  return [
    for (final cssContent in styles)
      if (!cssContent.contains('sourceMappingURL='))
        cssContent
      else
        cssContent.replaceFirstMapped(_sourceMapUrlRe, (m) {
          final sourceMapUrl = m[1]!;
          if (sourceMapUrl.startsWith('/') || sourceMapUrl.startsWith('data:') || _protocolRe.hasMatch(sourceMapUrl)) {
            return '/*# sourceMappingURL=$sourceMapUrl */';
          }
          return '/*# sourceMappingURL=${absoluteBaseHrefUrl.resolve(sourceMapUrl).path} */';
        }),
  ];
}

/// The styles of a component type as used by its renderers: added to the
/// [SharedStylesHost] each time a renderer is created for a component of the
/// type, removed when its view is destroyed (the style handling of Angular's
/// `NoneEncapsulationDomRenderer`).
final class ComponentStyles {
  ComponentStyles(this._host, this.styles, this.urls, this._removeOnDestroy);

  final SharedStylesHost _host;

  /// The styles, with placeholders replaced.
  final List<String> styles;

  /// The external stylesheet URLs, or null.
  final List<String>? urls;
  final bool _removeOnDestroy;

  /// Adds a usage of the styles (`applyStyles`).
  void apply() => _host.addStyles(styles, urls);

  /// Releases a usage of the styles, when `REMOVE_STYLES_ON_COMPONENT_DESTROY`
  /// is enabled.
  void release() {
    if (!_removeOnDestroy) return;
    // Styles are kept while leave animations run: the leaving elements
    // still need them.
    if (allLeavingAnimations.isEmpty) _host.removeStyles(styles, urls);
  }
}

/// The cached renderer of a component type (Angular's `rendererByCompId`).
final class _TypeRenderer {
  _TypeRenderer(this.renderer, this.styles, this.hostAttr);
  final Renderer renderer;
  final ComponentStyles? styles;

  /// The `_nghost-*` attribute (emulated encapsulation), or null.
  final String? hostAttr;
}

/// Angular's `DomRendererFactory2`, shared by all the renderers of an
/// application. Platforms subclass it to create their renderers.
///
/// Its configuration is read from the application injector bound with
/// [attach] (`APP_ID`, `CSP_NONCE`, `PLATFORM_ID`,
/// `REMOVE_STYLES_ON_COMPONENT_DESTROY`, `CSS_VAR_NAMESPACE`,
/// [SharedStylesHost]) the first time it is needed. Without an application
/// (renderers used directly), the defaults apply: `APP_ID` `'ng'`, no nonce,
/// styles removed on destroy, no namespace, and the platform's server mode.
abstract class DomRendererFactory {
  DomRendererFactory({required bool serverMode}) : _defaultServerMode = serverMode;

  final bool _defaultServerMode;
  Injector? _injector;

  /// The hydration runtime of the application (see `Renderer.hydration`),
  /// shared by every renderer of this factory.
  HydrationHooks? hydration;
  final Map<String, _TypeRenderer> _rendererByCompId = {};

  // Configuration, resolved lazily (the CSP nonce factory reads the DOM).
  String? _appId;
  bool? _serverMode;
  bool? _removeStylesOnCompDestroy;
  String? _cssVarNamespace;
  bool _nonceResolved = false;
  String? _nonce;
  SharedStylesHost? _sharedStylesHost;

  // ----- platform hooks -----

  /// DOM access for the styles.
  StyleDom get dom;

  /// The default renderer (Angular's `DefaultDomRenderer2`), returned for
  /// non-component views.
  Renderer get defaultRenderer;

  /// A renderer for components without encapsulation, releasing [styles]
  /// on destroy (Angular's `NoneEncapsulationDomRenderer`).
  Renderer createNoneRenderer(ComponentStyles styles);

  /// A renderer for emulated components: as [createNoneRenderer], and adds
  /// [contentAttr] to the elements it creates (Angular's
  /// `EmulatedEncapsulationDomRenderer2`).
  Renderer createEmulatedRenderer(ComponentStyles styles, String contentAttr);

  /// A renderer rendering the children of [hostElement] into its
  /// [shadowRoot], removing the shadow root from [stylesHost] (when given)
  /// on destroy (Angular's `ShadowDomRenderer`).
  Renderer createShadowRenderer(Object hostElement, Object shadowRoot, SharedStylesHost? stylesHost);

  // ----- configuration -----

  /// Binds the factory to the application [injector] (see the class doc).
  void attach(Injector injector) {
    _injector = injector;
    _rendererByCompId.clear();
    _appId = null;
    _serverMode = null;
    _removeStylesOnCompDestroy = null;
    _cssVarNamespace = null;
    _nonceResolved = false;
    _nonce = null;
    _sharedStylesHost = null;
    _eventManager = _get<EventManager>(EventManager);
    _tracing = _get<TracingService>(TRACING_SERVICE);
  }

  EventManager? _eventManager;
  TracingService? _tracing;

  /// The listener to bind instead of [callback]: wrapped by the
  /// [TracingService] of the application, if any.
  void Function(DomEvent event) traceListener(Object target, String eventName, void Function(DomEvent event) callback) =>
      _tracing?.wrapEventListener(target, eventName, callback) ?? callback;

  /// Adds the listener with the event plugin that supports [eventName]; null
  /// if there is none.
  void Function()? listenWithPlugin(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      _eventManager?.pluginFor(eventName)?.addEventListener(target, eventName, callback, options);

  T? _get<T>(Object token) => _injector?.get<T?>(token, optional: true);

  /// The application id (`APP_ID`).
  String get appId => _appId ??= _get<String>(APP_ID) ?? 'ng';

  /// Whether the application renders on the server (`PLATFORM_ID`):
  /// shadow DOM components are then rendered with emulated encapsulation.
  bool get serverMode {
    final cached = _serverMode;
    if (cached != null) return cached;
    final platformId = _get<String>(PLATFORM_ID);
    return _serverMode = platformId == null ? _defaultServerMode : platformId == 'server';
  }

  /// The CSP nonce of inserted style elements (`CSP_NONCE`).
  String? get nonce {
    if (!_nonceResolved) {
      _nonce = _get<String>(CSP_NONCE);
      _nonceResolved = true;
    }
    return _nonce;
  }

  bool get removeStylesOnCompDestroy =>
      _removeStylesOnCompDestroy ??= _get<bool>(REMOVE_STYLES_ON_COMPONENT_DESTROY) ?? true;

  /// The CSS variables namespace (`CSS_VAR_NAMESPACE`, default empty).
  String get cssVarNamespace => _cssVarNamespace ??= _get<String>(CSS_VAR_NAMESPACE) ?? '';

  /// The styles host of the application: the injector's [SharedStylesHost],
  /// or one owned by this factory.
  SharedStylesHost get sharedStylesHost => _sharedStylesHost ??=
      _get<SharedStylesHost>(SharedStylesHost) ?? SharedStylesHost(dom, appId, nonce: nonce, serverMode: serverMode);

  // ----- RendererFactory2 -----

  /// Angular's `DomRendererFactory2.createRenderer`.
  Renderer createRenderer(Object? element, RendererType? type) {
    if (element == null || type == null) return defaultRenderer;
    var encapsulation = type.encapsulation;
    if (serverMode &&
        (encapsulation == ViewEncapsulation.shadowDom ||
            encapsulation == ViewEncapsulation.experimentalIsolatedShadowDom)) {
      // The server DOM has no shadow roots, as Domino in Angular.
      encapsulation = ViewEncapsulation.emulated;
    }
    switch (encapsulation) {
      case ViewEncapsulation.shadowDom:
        return _createShadowRenderer(element, type, isolated: false);
      case ViewEncapsulation.experimentalIsolatedShadowDom:
        return _createShadowRenderer(element, type, isolated: true);
      case ViewEncapsulation.emulated:
      case ViewEncapsulation.none:
        final entry = _rendererByCompId[type.id] ??= _createTypeRenderer(type, encapsulation);
        // Renderers apply their type's encapsulation to each new host.
        entry.styles?.apply();
        final hostAttr = entry.hostAttr;
        if (hostAttr != null) defaultRenderer.setAttribute(element, hostAttr, '');
        return entry.renderer;
    }
  }

  List<String> _devStyles(List<String> styles) {
    // Only in development: production styles should carry no source maps.
    if (!ngDevModeEnabled) return styles;
    return addBaseHrefToCssSourceMap(dom.baseHref ?? '', styles);
  }

  _TypeRenderer _createTypeRenderer(RendererType type, ViewEncapsulation encapsulation) {
    final styles = _devStyles(type.styles);
    final externalStyles = type.getExternalStyles();
    if (encapsulation == ViewEncapsulation.emulated && styles.isEmpty && externalStyles == null) {
      // Nothing to scope: the attributes could not match any style. The
      // compiler emits such components without encapsulation (as Angular's
      // `compileComponentFromMetadata`); this covers definitions written by
      // hand.
      encapsulation = ViewEncapsulation.none;
    }
    if (encapsulation == ViewEncapsulation.emulated) {
      final compId = '$appId-${type.id}';
      final componentStyles = ComponentStyles(
          sharedStylesHost,
          _namespaceStyles(shimStylesContent(compId, styles), cssVarNamespace),
          type.getExternalStyles(compId),
          removeStylesOnCompDestroy);
      return _TypeRenderer(createEmulatedRenderer(componentStyles, shimContentAttribute(compId)), componentStyles,
          shimHostAttribute(compId));
    }
    final urls = externalStyles;
    if (styles.isEmpty && (urls == null || urls.isEmpty)) {
      // Nothing to add or release: the default renderer behaves the same.
      return _TypeRenderer(defaultRenderer, null, null);
    }
    final componentStyles =
        ComponentStyles(sharedStylesHost, _namespaceStyles(styles, cssVarNamespace), urls, removeStylesOnCompDestroy);
    return _TypeRenderer(createNoneRenderer(componentStyles), componentStyles, null);
  }

  Renderer _createShadowRenderer(Object element, RendererType type, {required bool isolated}) {
    final dom = this.dom;
    var shadowRoot = _replacedShadowRoot;
    if (shadowRoot == null) {
      shadowRoot = dom.attachShadow(element);
    } else {
      _replacedShadowRoot = null;
    }
    // The shadow root also gets the styles of the other components of the
    // application, unless isolated.
    final stylesHost = isolated ? null : sharedStylesHost;
    stylesHost?.addHost(shadowRoot);
    final styles = _namespaceStyles(shimStylesContent(type.id, _devStyles(type.styles)), cssVarNamespace);
    final nonce = this.nonce;
    final hasNonce = nonce != null && nonce.isNotEmpty;
    for (final style in styles) {
      final styleEl = dom.createElement('style');
      if (hasNonce) dom.setAttribute(styleEl, 'nonce', nonce);
      dom.setTextContent(styleEl, style);
      dom.appendChild(shadowRoot, styleEl);
    }
    // External stylesheets of shadow DOM components do not go through the
    // SharedStylesHost either.
    // TODO(upstream): Angular plans to consolidate style handling across
    // the DOM renderers.
    final urls = type.getExternalStyles();
    if (urls != null) {
      for (final url in urls) {
        final linkEl = createLinkElement(dom, url);
        if (hasNonce) dom.setAttribute(linkEl, 'nonce', nonce);
        dom.appendChild(shadowRoot, linkEl);
      }
    }
    return createShadowRenderer(element, shadowRoot, stylesHost);
  }

  /// The emptied shadow root of the component being replaced.
  Object? _replacedShadowRoot;

  /// See `Renderer.componentReplaced`.
  void componentReplaced(Object hostElement, String componentId) {
    _rendererByCompId.remove(componentId);
    final shadowRoot = dom.shadowRootOf(hostElement);
    if (shadowRoot != null) dom.setTextContent(shadowRoot, '');
    _replacedShadowRoot = shadowRoot;
  }

  /// Makes the style host of [hostElement] receive the application's
  /// styles (see `Renderer.addStyleHost`).
  void addStyleHost(Object hostElement) => sharedStylesHost.addHost(dom.styleHostOf(hostElement));
}
