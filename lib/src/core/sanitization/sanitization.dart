// Port of angular/packages/core/src/sanitization/sanitization.ts: the
// sanitization instructions called by compiled templates (`ɵɵsanitizeHtml`,
// `ɵɵsanitizeStyle`, `ɵɵsanitizeUrl`, `ɵɵsanitizeResourceUrl`,
// `ɵɵsanitizeScript`, `ɵɵtrustConstantHtml`, `ɵɵtrustConstantResourceUrl`,
// `ɵɵsanitizeUrlOrResourceUrl`, `ɵɵvalidateAttribute`) and
// `validateAgainstEventProperties`.
//
// Differences from Angular, all forced by the absence of global LView state:
// * Angular reads the app's `Sanitizer` from `getLView()[ENVIRONMENT]` and the
//   document from `getDocument()`. Here every instruction receives the
//   view's [SanitizationEnvironment] (resolved once per root component and
//   shared by all its views, like Angular's `LView[ENVIRONMENT]`).
// * Angular resolves the element of host bindings (tag `'#host'`) and the
//   namespace from the selected TNode. Here generated code passes the
//   element's static namespace and, for host bindings, the native element.
// * Values typed `TrustedHTML | string` in Angular are `Object` here: a
//   [String], or a JS Trusted Types object in browsers that enforce them.
//
// TODO(security): with Trusted Types enforced, `sanitizeHtml` /
// `sanitizeResourceUrl` / `sanitizeScript` return JS TrustedHTML /
// TrustedScriptURL / TrustedScript objects. `Renderer.setProperty` accepts
// them (Object), but `Renderer.setAttribute` takes a String, so attribute
// bindings to TT sinks (e.g. `[attr.srcdoc]`, `[attr.src]` on <script>)
// would stringify them and violate the CSP. Renderer.setAttribute needs an
// Object value that the browser renderer passes through untouched.
import '../../common/util/js.dart' show jsToString;
import '../di/injector.dart';
import '../render/renderer.dart';
import 'bypass.dart';
import 'dom_security_schema.dart';
import 'html_sanitizer.dart';
import 'iframe_attrs_validation.dart';
import 'inert_body.dart';
import 'sanitization_errors.dart';
import 'sanitizer.dart';
import 'trusted_types.dart';
import 'url_sanitizer.dart';

/// Reads properties of live (rendered) elements that the sanitization
/// instructions need when the element is only known at runtime: host
/// bindings (Angular resolves `'#host'` through `element.tagName` and
/// `namespaceURI`) and `validateAttribute` (`getAttributeNames` /
/// `getAttribute` of SVG animation elements). Provided by each platform
/// through DI under this type.
abstract class SanitizationDomAdapter {
  const SanitizationDomAdapter();

  /// DOM `Element.tagName`.
  String tagName(Object element);

  /// DOM `Element.namespaceURI`.
  String? namespaceUri(Object element);

  /// DOM `Element.getAttributeNames()`.
  List<String> getAttributeNames(Object element);

  /// DOM `Element.getAttribute(name)`.
  String? getAttribute(Object element, String name);
}

/// The sanitization state of an application's views: Angular's
/// `LView[ENVIRONMENT].sanitizer` plus the platform's inert-document strategy
/// (Angular: `getDocument()` + `getInertBodyHelper`) and element
/// introspection.
///
/// Resolve it once per root component with [SanitizationEnvironment.fromInjector]
/// and share it with every view of the component tree; the instructions only
/// read its fields.
final class SanitizationEnvironment {
  const SanitizationEnvironment({this.sanitizer, this.inertBodyHelper, this.domAdapter});

  /// Resolves the environment from [injector] (Angular:
  /// `rootViewInjector.get(Sanitizer, null)` in `ComponentFactory.create`).
  factory SanitizationEnvironment.fromInjector(Injector injector) => SanitizationEnvironment(
        sanitizer: injector.get<Sanitizer?>(Sanitizer, optional: true),
        inertBodyHelper: injector.get<InertBodyHelper<Object>?>(InertBodyHelper, optional: true),
        domAdapter: injector.get<SanitizationDomAdapter?>(SanitizationDomAdapter, optional: true),
      );

  /// The application's custom [Sanitizer], if any. When set it handles every
  /// sanitization (the built-in sanitizers are not used).
  final Sanitizer? sanitizer;

  /// The platform's inert-document strategy, used by the built-in HTML
  /// sanitizer.
  final InertBodyHelper<Object>? inertBodyHelper;

  /// The platform's element introspection (host bindings, `validateAttribute`).
  final SanitizationDomAdapter? domAdapter;

  /// [inertBodyHelper], or a [StateError] if the platform did not provide one
  /// (sanitization fails closed instead of letting HTML through).
  InertBodyHelper<Object> get requireInertBodyHelper =>
      inertBodyHelper ??
      (throw StateError('No InertBodyHelper is provided: HTML cannot be sanitized. Bootstrap the application '
          'with the browser or server platform, or add provideBrowserSanitization() / '
          'provideServerSanitization() to its providers.'));

  SanitizationDomAdapter get _requireDomAdapter =>
      domAdapter ??
      (throw StateError('No SanitizationDomAdapter is provided: the element of a host binding cannot be '
          'resolved. Bootstrap the application with the browser or server platform.'));
}

/// Throws NG0905 when [element], of any namespace and prefix, is a
/// `<script>`: it cannot host a component (Angular's
/// `assertNotScriptHostElement`).
void assertNotScriptHostElement(Object element, SanitizationDomAdapter? dom) {
  if (dom == null) return;
  final tagName = dom.tagName(element).toLowerCase();
  if (tagName != 'script' && !tagName.endsWith(':script')) return;
  throw sanitizationRuntimeError(
      SanitizationErrorCode.unsafeValueInScript, () => '"<script>" tag is not allowed as a component host element.');
}

/// Angular's `TNodeName.DynamicHost`: the tag name used by host bindings,
/// whose element is only known at runtime.
const String dynamicHostTagName = '#host';

/// Angular's `renderStringify`.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
String _renderStringify(Object? value) => value is String ? value : (value == null ? '' : jsToString(value));

/// An `html` sanitizer which converts untrusted `html` **string** into
/// trusted string by removing dangerous content (Angular's `ɵɵsanitizeHtml`).
///
/// This method parses the `html` and locates potentially dangerous content
/// (such as urls and javascript) and removes it.
///
/// It is possible to mark a string as trusted by calling
/// [bypassSanitizationTrustHtml].
///
/// When [tagName] and [propName] are given (host bindings), the value is
/// returned untouched unless the property is an HTML security context of
/// that element; see [sanitizeUrlOrResourceUrl] for [namespace] and
/// [element].
///
/// Returns `html` which is safe to display to user, because all of the
/// dangerous javascript and urls have been removed (a `TrustedHTML` when
/// Trusted Types are enabled).
Object? sanitizeHtml(
  Object? unsafeHtml,
  SanitizationEnvironment env, {
  String? tagName,
  String? propName,
  String? namespace,
  Object? element,
}) {
  if (tagName != null &&
      propName != null &&
      _getSecurityContext(env, tagName, propName, namespace, element) != SecurityContext.HTML) {
    return unsafeHtml;
  }

  final sanitizer = env.sanitizer;
  if (sanitizer != null) {
    return trustedHTMLFromStringBypass(sanitizer.sanitize(SecurityContext.HTML, unsafeHtml) ?? '');
  }
  if (allowSanitizationBypassAndThrow(unsafeHtml, BypassType.html)) {
    return trustedHTMLFromStringBypass(unwrapSafeValueString(unsafeHtml));
  }
  return sanitizeHtmlInternal(env.requireInertBodyHelper, _renderStringify(unsafeHtml));
}

/// A `style` sanitizer which converts untrusted `style` **string** into
/// trusted string by removing dangerous content (Angular's `ɵɵsanitizeStyle`).
///
/// It is possible to mark a string as trusted by calling
/// [bypassSanitizationTrustStyle].
String sanitizeStyle(Object? unsafeStyle, SanitizationEnvironment env) {
  final sanitizer = env.sanitizer;
  if (sanitizer != null) {
    return sanitizer.sanitize(SecurityContext.STYLE, unsafeStyle) ?? '';
  }
  if (allowSanitizationBypassAndThrow(unsafeStyle, BypassType.style)) {
    return unwrapSafeValueString(unsafeStyle);
  }
  return _renderStringify(unsafeStyle);
}

/// A `url` sanitizer which converts untrusted `url` **string** into trusted
/// string by removing dangerous content (Angular's `ɵɵsanitizeUrl`).
///
/// This method parses the `url` and locates potentially dangerous content
/// (such as javascript) and removes it.
///
/// It is possible to mark a string as trusted by calling
/// [bypassSanitizationTrustUrl].
///
/// Returns a `url` string which is safe to bind to the `src` properties such
/// as `<img src>`, because all of the dangerous javascript has been removed.
String sanitizeUrl(Object? unsafeUrl, SanitizationEnvironment env) {
  final sanitizer = env.sanitizer;
  if (sanitizer != null) {
    return sanitizer.sanitize(SecurityContext.URL, unsafeUrl) ?? '';
  }
  if (allowSanitizationBypassAndThrow(unsafeUrl, BypassType.url)) {
    return unwrapSafeValueString(unsafeUrl);
  }
  return sanitizeUrlInternal(_renderStringify(unsafeUrl));
}

/// A `url` sanitizer which only lets trusted `url`s through (Angular's
/// `ɵɵsanitizeResourceUrl`).
///
/// This passes only `url`s marked trusted by calling
/// [bypassSanitizationTrustResourceUrl]. `null` is not considered unsafe and
/// is mapped to an empty string, so that a resource URL binding can be
/// cleared without having to provide a trusted placeholder value.
///
/// Returns a `url` which is safe to bind to the `src` properties such as
/// `<iframe src>`, because only trusted `url`s have been allowed to pass (a
/// `TrustedScriptURL` when Trusted Types are enabled).
Object sanitizeResourceUrl(Object? unsafeResourceUrl, SanitizationEnvironment env) {
  final sanitizer = env.sanitizer;
  if (sanitizer != null) {
    return trustedScriptURLFromStringBypass(sanitizer.sanitize(SecurityContext.RESOURCE_URL, unsafeResourceUrl) ?? '');
  }
  if (unsafeResourceUrl == null) {
    // Consistent with `DomSanitizer.sanitize`, which returns `null` for nullish values: there is
    // nothing to sanitize, and setting the property to `''` avoids a request to `'null'`.
    return trustedScriptURLFromStringBypass('');
  }
  if (allowSanitizationBypassAndThrow(unsafeResourceUrl, BypassType.resourceUrl)) {
    return trustedScriptURLFromStringBypass(unwrapSafeValueString(unsafeResourceUrl));
  }
  throw sanitizationRuntimeError(
    SanitizationErrorCode.unsafeValueInResourceUrl,
    () => 'unsafe value used in a resource URL context (see $xssSecurityUrl)',
  );
}

/// A `script` sanitizer which only lets trusted javascript through (Angular's
/// `ɵɵsanitizeScript`).
///
/// This passes only `script`s marked trusted by calling
/// [bypassSanitizationTrustScript].
///
/// Returns a `TrustedScript` when Trusted Types are enabled, the string
/// otherwise.
Object sanitizeScript(Object? unsafeScript, SanitizationEnvironment env) {
  final sanitizer = env.sanitizer;
  if (sanitizer != null) {
    return trustedScriptFromStringBypass(sanitizer.sanitize(SecurityContext.SCRIPT, unsafeScript) ?? '');
  }
  if (allowSanitizationBypassAndThrow(unsafeScript, BypassType.script)) {
    return trustedScriptFromStringBypass(unwrapSafeValueString(unsafeScript));
  }
  throw sanitizationRuntimeError(
    SanitizationErrorCode.unsafeValueInScript,
    () => 'unsafe value used in a script context',
  );
}

/// Promotes a constant from an application template to a `TrustedHTML`
/// (Angular's `ɵɵtrustConstantHtml` template tag).
///
/// @security This is a security-sensitive function and should only be used
/// to convert constant values of attributes and properties found in
/// application-provided Angular templates to TrustedHTML. Generated code
/// only ever passes a string literal (Angular verifies at runtime that its
/// template literal has no interpolation; the ngx compiler guarantees it
/// statically).
Object trustConstantHtml(String html) => trustedHTMLFromString(html);

/// Promotes a constant from an application template to a `TrustedScriptURL`
/// (Angular's `ɵɵtrustConstantResourceUrl` template tag).
///
/// @security See [trustConstantHtml].
Object trustConstantResourceUrl(String url) => trustedScriptURLFromString(url);

/// Signature of the URL sanitizers returned by [getUrlSanitizer].
typedef UrlSanitizerFn = Object Function(Object? unsafeUrl, SanitizationEnvironment env);

/// Detects which sanitizer to use for URL property, based on tag name and
/// prop name (Angular's `getUrlSanitizer`).
///
/// The rules are based on the URL and RESOURCE_URL context config from
/// `dom_security_schema.dart`. If tag and prop names don't match URL or
/// Resource URL schema, no sanitizer is required.
UrlSanitizerFn? getUrlSanitizer(
  SanitizationEnvironment env,
  String tag,
  String prop, {
  String? namespace,
  Object? element,
}) {
  switch (_getSecurityContext(env, tag, prop, namespace, element)) {
    case SecurityContext.RESOURCE_URL:
      return sanitizeResourceUrl;
    case SecurityContext.URL:
      return sanitizeUrl;
    default:
      return null;
  }
}

/// Sanitizes URL, selecting sanitizer function based on tag and property
/// names (Angular's `ɵɵsanitizeUrlOrResourceUrl`).
///
/// This function is used in case we can't define security context at compile
/// time, when only prop name is available. This happens when we generate host
/// bindings for Directives/Components. The host element is unknown at compile
/// time, so we defer calculation of specific sanitizer to runtime.
///
/// [tag] is the target element tag name (`'#host'` for host bindings, which
/// requires the native [element]), [prop] the name of the property that
/// contains the value and [namespace] the element's short namespace
/// (`'svg'`, `'math'`) when known.
Object? sanitizeUrlOrResourceUrl(
  Object? unsafeUrl,
  SanitizationEnvironment env,
  String tag,
  String prop, {
  String? namespace,
  Object? element,
}) {
  switch (_getSecurityContext(env, tag, prop, namespace, element)) {
    case SecurityContext.RESOURCE_URL:
      return sanitizeResourceUrl(unsafeUrl, env);
    case SecurityContext.URL:
      return sanitizeUrl(unsafeUrl, env);
    default:
      return unsafeUrl;
  }
}

/// The value written to the `src` property of an `<img>` or `<video>`
/// (Angular's `unwrapImgVideoSrcValue`): `src` is not sanitized there, but
/// trusted values are unwrapped and null is an empty URL, never a request to
/// `null`.
Object imgVideoSrc(Object? value) => value == null ? '' : unwrapSafeValue(value)!;

/// [imgVideoSrc] for a host binding, whose [element] is known at runtime
/// only. A null [attribute] value removes the attribute.
Object? hostSrc(Object? value, SanitizationEnvironment env, Object element, {bool attribute = false}) {
  final tag = _resolveElement(env, dynamicHostTagName, null, element).$2;
  if (tag != 'img' && tag != 'video') return value;
  return attribute ? unwrapSafeValue(value) : imgVideoSrc(value);
}

/// Angular's `validateAgainstEventProperties`: rejects bindings to `on*`
/// event-handler properties (and names starting with a colon).
void validateAgainstEventProperties(String name) {
  if (name.startsWith(':')) {
    final errorMessage = "Invalid property name '$name'. Property names cannot start with a colon.";
    throw RuntimeError(SanitizationErrorCode.invalidEventBinding, errorMessage);
  }
  final colonIdx = name.lastIndexOf(':');
  final localName = colonIdx > -1 ? name.substring(colonIdx + 1) : name;
  if (localName.toLowerCase().startsWith('on')) {
    final errorMessage = "Binding to event property '$name' is disallowed for security reasons, "
        'please use (${localName.substring(2)})=...'
        "\nIf '$name' is a directive input, make sure the directive is imported by the"
        ' current module.';
    throw RuntimeError(SanitizationErrorCode.invalidEventBinding, errorMessage);
  }
}

SecurityContext _getSecurityContext(
  SanitizationEnvironment env,
  String tagName,
  String propName,
  String? namespace,
  Object? element,
) {
  final (resolvedNamespace, resolvedTagName) = _resolveElement(env, tagName, namespace, element);
  return checkSecurityContext(resolvedTagName, propName, resolvedNamespace);
}

/// Angular's `splitNsName(name, false)` (packages/core/src/render3/util/tags.ts).
(String?, String) _splitNsName(String elementName) {
  if (elementName.isEmpty || elementName.codeUnitAt(0) != 0x3A /* : */) {
    return (null, elementName);
  }
  final colonIndex = elementName.indexOf(':', 1);
  if (colonIndex == -1 || colonIndex == 1) {
    return (null, elementName);
  }
  return (elementName.substring(1, colonIndex), elementName.substring(colonIndex + 1));
}

/// Angular's `resolveElement`: the short namespace and lower-case tag name
/// of the element a binding applies to. [namespace] is the element's static
/// namespace (Angular's `tNode.namespace`); [element] the native element,
/// required for [dynamicHostTagName].
(String?, String) _resolveElement(
  SanitizationEnvironment env,
  String tagName,
  String? namespace,
  Object? element,
) {
  var tag = tagName.toLowerCase();
  final splitResult = _splitNsName(tag);
  if (splitResult.$1 != null) {
    return splitResult;
  }

  var ns = namespace;
  if (tag == dynamicHostTagName && element != null) {
    final dom = env._requireDomAdapter;
    final nativeTagName = dom.tagName(element);
    if (nativeTagName.isNotEmpty) {
      tag = nativeTagName.toLowerCase();
    }
    if (ns == null) {
      final namespaceUri = dom.namespaceUri(element);
      ns = namespaceUri == null ? null : namespaceUrisToShortNames[namespaceUri];
    }
  }

  return (ns, tag);
}

/// Set of attributes that are sensitive and should be sanitized.
const Set<String> _securitySensitiveAttributeNames = {'href', 'xlink:href'};

/// See the DOM security schema (dom_security_schema.dart); keep in sync.
const Map<String, Map<String, Set<String>>> _svgAnimationSensitiveStaticValues = {
  'animate': {
    'to': _securitySensitiveAttributeNames,
    'values': _securitySensitiveAttributeNames,
    'from': _securitySensitiveAttributeNames,
  },
  'set': {'to': _securitySensitiveAttributeNames},
};

/// Angular's `getTemplateLocationDetails`.
String _templateLocationDetails(Object? component) {
  if (component == null) return '';
  final name = component.toString();
  return name.isEmpty ? '' : " (used in the '$name' component template)";
}

/// Validates that the attribute binding is safe to use (Angular's
/// `ɵɵvalidateAttribute`).
///
/// [value] is the value of the attribute, [tagName] the name of the tag
/// (`'#host'` for host bindings) and [attributeName] the name of the
/// attribute.
///
/// [element] is the native element the binding applies to (Angular's
/// selected TNode; pass null when there is none), [namespace] its static
/// short namespace, [renderer] the renderer of the view (required with an
/// [element], to neutralize `<iframe>`s) and [component] the type of the
/// component whose template declares the binding (for dev-mode messages).
T validateAttribute<T>(
  T value,
  SanitizationEnvironment env,
  String tagName,
  String attributeName, {
  Object? element,
  String? namespace,
  Renderer? renderer,
  Object? component,
}) {
  final (resolvedNamespace, resolvedTagName) = _resolveElement(env, tagName, namespace, element);
  final securityContext = checkSecurityContext(resolvedTagName, attributeName, resolvedNamespace);

  if (securityContext != SecurityContext.ATTRIBUTE_NO_BINDING) {
    return value;
  }

  if (element != null) {
    if (resolvedTagName == 'iframe') {
      if (renderer == null) {
        throw ArgumentError.notNull('renderer');
      }
      enforceIframeSecurity(element, renderer);
    } else if (resolvedNamespace == svgNamespace || resolvedNamespace == null || resolvedNamespace.isEmpty) {
      final config = _svgAnimationSensitiveStaticValues[resolvedTagName]?[attributeName.toLowerCase()];
      if (config != null) {
        final attributeNameValue = _getSecuritySensitiveSvgAnimationAttributeName(env._requireDomAdapter, element, config);

        if (attributeNameValue != null) {
          throw sanitizationRuntimeError(
            SanitizationErrorCode.unsafeAttributeBinding,
            () => 'Angular has detected that the `$attributeName` was applied '
                'as a binding to the <$resolvedTagName> element${_templateLocationDetails(component)}. '
                'For security reasons, the `$attributeName` can be set on the <$resolvedTagName> element '
                "as a static attribute only when the \"attributeName\" is set to '$attributeNameValue'. \n"
                'To fix this, switch the `$attributeNameValue` binding to a static attribute '
                'in a template or in host bindings section.',
          );
        }

        return value;
      }
    }
  }

  throw sanitizationRuntimeError(
    SanitizationErrorCode.unsafeAttributeBinding,
    () => 'Angular has detected that the `$attributeName` was applied '
        'as a binding to the <$resolvedTagName> element'
        '${element != null ? _templateLocationDetails(component) : ''}. '
        'For security reasons, the `$attributeName` can be set on the <$resolvedTagName> element '
        'as a static attribute only. \n'
        'To fix this, switch the `$attributeName` binding to a static attribute '
        'in a template or in host bindings section.',
  );
}

String? _getSecuritySensitiveSvgAnimationAttributeName(
  SanitizationDomAdapter dom,
  Object element,
  Set<String> validationConfig,
) {
  for (final attributeName in dom.getAttributeNames(element)) {
    if (attributeName.toLowerCase() != 'attributename') {
      continue;
    }

    final attributeNameValue = dom.getAttribute(element, attributeName);
    if (attributeNameValue != null && validationConfig.contains(attributeNameValue.toLowerCase())) {
      return attributeNameValue;
    }
  }

  return null;
}
