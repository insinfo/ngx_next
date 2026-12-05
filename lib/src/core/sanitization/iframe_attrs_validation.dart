// Port of angular/packages/core/src/sanitization/iframe_attrs_validation.ts.
import '../render/renderer.dart';
import 'trusted_types.dart';

/// Enforces security by neutralizing an `<iframe>` if a security-sensitive
/// attribute is set.
///
/// This function is invoked at runtime when a security-sensitive attribute is
/// bound to an `<iframe>`. It clears the `src` and `srcdoc` attributes and
/// removes the `<iframe>` from the DOM to prevent potential security risks.
///
/// Angular reads the renderer from the current LView; ngx_next views pass
/// their [renderer] explicitly.
void enforceIframeSecurity(Object iframe, Renderer renderer) {
  // Unset previously applied `src` and `srcdoc` if we come across a situation when
  // a security-sensitive attribute is set later via an attribute/property binding.
  renderer.setProperty(iframe, 'src', '');
  renderer.setProperty(iframe, 'srcdoc', trustedHTMLFromString(''));

  // Also remove the <iframe> from the document (Angular's `nativeRemoveNode`).
  renderer.removeChild(renderer.parentNode(iframe), iframe);
}
