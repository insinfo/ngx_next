// What the signal forms need from the DOM, outside of a browser.
import '../../../core/di/injector.dart';
import 'input_validity_monitor.dart';

/// Whether there is a document whose nodes can be compared and rendered.
const bool hasDom = false;

/// Whether [a] comes after [b] in the document.
bool isAfterInDom(Object a, Object b) => false;

/// Calls `onMutation` when the `<option>`s of a `<select>` change.
void observeSelectMutations(Object select, void Function() onMutation, DestroyRef destroyRef) {}

InputValidityMonitor createInputValidityMonitor() => const _NoopInputValidityMonitor();

class _NoopInputValidityMonitor implements InputValidityMonitor {
  const _NoopInputValidityMonitor();

  @override
  void watchValidity(DestroyRef destroyRef, Object element, void Function() callback) {}

  @override
  bool isBadInput(Object element) => false;
}
