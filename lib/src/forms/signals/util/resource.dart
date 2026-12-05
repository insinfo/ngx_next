// Resource helpers used by signal forms. The resource API itself is core's
// (`lib/src/core/resource`), re-exported here so the resources a user
// creates (including `httpResource`) plug directly into
// `validateAsync`/`validateHttp`.
import '../../../core/resource/resource.dart';

export '../../../core/resource/debounce.dart' show debounced, DebounceTimer, DebounceWaitFn;
export '../../../core/resource/from_snapshots.dart' show resourceFromSnapshots;
export '../../../core/resource/resource.dart'
    show
        Resource,
        ResourceRef,
        WritableResource,
        ResourceStatus,
        ResourceSnapshot,
        ResourceValueSnapshot,
        ResourceErrorSnapshot,
        ResourceStreamItem,
        ResourceStreamValue,
        ResourceStreamError,
        ResourceLoaderParams,
        ResourceLoader,
        ResourceStreamingLoader,
        ResourceParamsContext,
        ResourceParamsStatus,
        ResourceDependencyError,
        ResourceValueError,
        ResourceAbortSignal,
        isInParamsFunction,
        resource;

/// Reads [resource] inside a `params` function (Angular's `params: ({chain})
/// => chain(resource)`).
T chainResource<T>(Resource<T> resource) => resourceParamsContext.chain(resource);

