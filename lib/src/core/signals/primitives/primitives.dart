/// Port of `@angular/core/primitives/signals` (index.ts).
///
/// Low-level reactive graph used by the framework. Application code should
/// use `package:ngx_next/src/core/signals/signals.dart` instead.
///
/// Not ported: `formatter.ts` (Chrome devtools formatter) and `weak_ref.ts`
/// (JS `WeakRef` polyfill hook) are JS/devtools specific.
library;

export 'computed.dart';
export 'effect.dart';
export 'equality.dart';
export 'errors.dart';
export 'graph.dart';
export 'linked_signal.dart';
export 'signal.dart';
export 'untracked.dart';
export 'watch.dart';
