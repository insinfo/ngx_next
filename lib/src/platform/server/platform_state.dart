// Port of angular/packages/platform-server/src/platform_state.ts.
import 'dom.dart';

/// The document of a server render. Can be injected, e.g. by the
/// `BEFORE_APP_SERIALIZED` callbacks.
class PlatformState {
  PlatformState(this._document);

  final SDocument _document;

  /// The current state of the platform as HTML.
  String renderToString() => _document.serialize();

  /// The current DOM.
  SDocument getDocument() => _document;
}
