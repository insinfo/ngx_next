// Port of packages/core/src/render3/chained_injector.ts and
// NOT_FOUND_CHECK_ONLY_ELEMENT_INJECTOR (view/provider_flags.ts).
import 'injector.dart';

/// Angular's `NOT_FOUND_CHECK_ONLY_ELEMENT_INJECTOR`: the not-found value a
/// [ChainedInjector] passes to its first injector. A [ChainedInjector]
/// receiving it does not consult its own [ChainedInjector.parentInjector].
const Object notFoundCheckOnlyElementInjector = _NotFoundCheckOnlyElementInjector();

final class _NotFoundCheckOnlyElementInjector {
  const _NotFoundCheckOnlyElementInjector();
}

/// An injector of a few more tokens than [parent], like that of a router
/// outlet: the debug APIs continue with [parent].
abstract interface class LinkedInjector implements Injector {
  Injector get parent;
}

/// Injector of a component created with an explicit environment injector
/// (`ViewContainerRef.createComponent(environmentInjector: ...)`): resolves
/// from [injector] first, then from [parentInjector].
final class ChainedInjector extends Injector {
  ChainedInjector(this.injector, this.parentInjector);

  final Injector injector;
  final Injector parentInjector;

  @override
  String? get debugSource => parentInjector.debugSource;

  @override
  Object? getOrNotFound(Object token, Object? notFound, {bool self = false, bool skipSelf = false, bool host = false}) {
    final value =
        injector.getOrNotFound(token, notFoundCheckOnlyElementInjector, self: self, skipSelf: skipSelf, host: host);
    // Found, or the caller is itself a ChainedInjector checking only the
    // element side of the chain.
    if (!identical(value, notFoundCheckOnlyElementInjector) || identical(notFound, notFoundCheckOnlyElementInjector)) {
      return value;
    }
    return parentInjector.getOrNotFound(token, notFound, self: self, skipSelf: skipSelf, host: host);
  }
}
