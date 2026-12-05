// Port of angular/packages/forms/signals/src/field/resolution.ts.
import '../field/context.dart';

/// Internal logic function: receives the field context of the field being
/// evaluated. User `LogicFn<T, R>`s (`R Function(FieldContext<T>)`) erase to
/// this type at runtime because `FieldContext<T>` is an extension type.
typedef RawLogicFn = Object? Function(FieldNodeContext ctx);

int _boundPathDepth = 0;

/// Depth of the path node a logic function was bound to; used to resolve
/// relative paths (see `FieldNodeContext.resolve`).
int getBoundPathDepth() => _boundPathDepth;

/// Wraps [fn] so that [getBoundPathDepth] returns [depth] while it runs.
RawLogicFn setBoundPathDepthForResolution(RawLogicFn fn, int depth) {
  return (FieldNodeContext ctx) {
    try {
      _boundPathDepth = depth;
      return fn(ctx);
    } finally {
      _boundPathDepth = 0;
    }
  };
}
