// Port of angular/packages/core/src/util/security/trusted_types.ts,
// trusted_types_bypass.ts and trusted_type_defs.ts.
//
// Angular lazily creates two Trusted Types policies on `globalThis.trustedTypes`:
// `angular` (for values Angular itself made safe, e.g. sanitizer output and
// constant template attributes) and `angular#unsafe-bypass` (for values that
// come from custom sanitizers or the `bypassSecurityTrust*` APIs). When
// Trusted Types are unavailable, strings are used instead.
//
// This library is platform-neutral: the browser platform installs a
// [TrustedTypePolicyFactory] backed by `window.trustedTypes`
// (lib/src/platform/browser/dom_sanitizer_impl.dart), feature-detected. With
// no factory installed (VM, server, browsers without Trusted Types) every
// function below returns its input string unchanged, which is exactly
// Angular's fallback.
//
// The returned "trusted" values are opaque [Object]s: either the input
// [String] or a JS `TrustedHTML`/`TrustedScript`/`TrustedScriptURL` object
// that the browser renderer passes to the DOM sink untouched.
//
// @security All use of this library is security-sensitive and should go
// through security review.

/// The subset of the Trusted Types `TrustedTypePolicy` used by Angular.
abstract class TrustedTypePolicy {
  /// Returns a `TrustedHTML` wrapping [input].
  Object createHTML(String input);

  /// Returns a `TrustedScript` wrapping [input].
  Object createScript(String input);

  /// Returns a `TrustedScriptURL` wrapping [input].
  Object createScriptURL(String input);
}

/// Creates the Trusted Types policy named [policyName] whose `create*`
/// callbacks return their input unchanged, or returns null when Trusted
/// Types are not supported/enabled or the policy cannot be created (e.g.
/// `trustedTypes.createPolicy` throws because the name is already registered
/// or disallowed by the CSP `trusted-types` directive).
typedef TrustedTypePolicyFactory = TrustedTypePolicy? Function(String policyName);

/// Name of the policy used for values sanitized/trusted by Angular itself.
const String angularTrustedTypesPolicyName = 'angular';

/// Name of the policy used for custom sanitizers and `bypassSecurityTrust*`.
const String angularBypassTrustedTypesPolicyName = 'angular#unsafe-bypass';

TrustedTypePolicyFactory? _policyFactory;

// Lazily created policies; `_xCreated` distinguishes "not created yet" from
// "unsupported" (Angular uses `undefined` vs `null`).
TrustedTypePolicy? _policy;
bool _policyCreated = false;
TrustedTypePolicy? _bypassPolicy;
bool _bypassPolicyCreated = false;

/// Installs the platform's Trusted Types backend. Only the first factory
/// installed is used: Trusted Types policies are per JavaScript realm and can
/// only be created once, so re-installing must not drop the created policies.
void installTrustedTypePolicyFactory(TrustedTypePolicyFactory factory) {
  _policyFactory ??= factory;
}

/// Whether a Trusted Types backend has been installed.
bool get hasTrustedTypePolicyFactory => _policyFactory != null;

/// Testing only: forgets the installed factory and the created policies.
void debugResetTrustedTypes() {
  _policyFactory = null;
  _policy = null;
  _policyCreated = false;
  _bypassPolicy = null;
  _bypassPolicyCreated = false;
}

/// Returns the `angular` policy, or null if Trusted Types are not
/// enabled/supported. The first call creates the policy.
TrustedTypePolicy? _getPolicy() {
  if (!_policyCreated) {
    final factory = _policyFactory;
    // Without a backend the policy stays "not created", so that a backend
    // installed later (at platform bootstrap) is still picked up.
    if (factory == null) return null;
    _policyCreated = true;
    _policy = factory(angularTrustedTypesPolicyName);
  }
  return _policy;
}

/// Returns the `angular#unsafe-bypass` policy, or null if Trusted Types are
/// not enabled/supported. The first call creates the policy.
TrustedTypePolicy? _getBypassPolicy() {
  if (!_bypassPolicyCreated) {
    final factory = _policyFactory;
    if (factory == null) return null;
    _bypassPolicyCreated = true;
    _bypassPolicy = factory(angularBypassTrustedTypesPolicyName);
  }
  return _bypassPolicy;
}

/// Unsafely promote a string to a TrustedHTML, falling back to strings when
/// Trusted Types are not available.
///
/// @security This is a security-sensitive function; any use of this function
/// must go through security review. In particular, it must be assured that the
/// provided string will never cause an XSS vulnerability if used in a context
/// that will be interpreted as HTML by a browser, e.g. when assigning to
/// element.innerHTML.
Object trustedHTMLFromString(String html) => _getPolicy()?.createHTML(html) ?? html;

/// Unsafely promote a string to a TrustedScriptURL, falling back to strings
/// when Trusted Types are not available.
///
/// @security This is a security-sensitive function; any use of this function
/// must go through security review. In particular, it must be assured that the
/// provided string will never cause an XSS vulnerability if used in a context
/// that will cause a browser to load and execute a resource, e.g. when
/// assigning to script.src.
Object trustedScriptURLFromString(String url) => _getPolicy()?.createScriptURL(url) ?? url;

/// Unsafely promote a string to a TrustedHTML, falling back to strings when
/// Trusted Types are not available.
///
/// @security This is a security-sensitive function; any use of this function
/// must go through security review. In particular, it must be assured that it
/// is only passed strings that come directly from custom sanitizers or the
/// bypassSecurityTrust* functions.
Object trustedHTMLFromStringBypass(String html) => _getBypassPolicy()?.createHTML(html) ?? html;

/// Unsafely promote a string to a TrustedScript, falling back to strings when
/// Trusted Types are not available.
///
/// @security See [trustedHTMLFromStringBypass].
Object trustedScriptFromStringBypass(String script) => _getBypassPolicy()?.createScript(script) ?? script;

/// Unsafely promote a string to a TrustedScriptURL, falling back to strings
/// when Trusted Types are not available.
///
/// @security See [trustedHTMLFromStringBypass].
Object trustedScriptURLFromStringBypass(String url) => _getBypassPolicy()?.createScriptURL(url) ?? url;
