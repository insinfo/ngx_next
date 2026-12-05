// Reads the selected `<option>` values of a `<select multiple>` change
// event target (`HTMLSelectElement.selectedOptions`, falling back to the
// `selected` options, as Angular's SelectMultipleControlValueAccessor does).
//
// TODO(forms): needs a platform-neutral core API (e.g.
// `DomEventTarget.selectedOptionValues`); until then the platform node is
// read directly: `web.HTMLSelectElement` in the browser, the server DOM's
// `SElement` on the VM.
export 'select_options_vm.dart' if (dart.library.js_interop) 'select_options_web.dart';
