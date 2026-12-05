/// The ngx DevTools backend (port of Angular DevTools' ng-devtools-backend).
///
/// Browser apps built in dev mode install it automatically on bootstrap
/// (opt out with `-Dngx.devtools=false`). This library exposes the
/// platform-neutral backend, e.g. to drive it over an [InMemoryMessageBus]
/// in tests.
library;

export 'devtools_protocol.dart';
export 'src/devtools/backend/client_event_subscribers.dart';
export 'src/devtools/backend/config.dart';
export 'src/devtools/backend/directive_forest.dart';
export 'src/devtools/backend/directive_state.dart';
export 'src/devtools/backend/host.dart';
export 'src/devtools/backend/injector_tree.dart';
export 'src/devtools/backend/object_access.dart';
export 'src/devtools/backend/profiler.dart';
export 'src/devtools/backend/router_tree.dart' show getRouterInstance, parseRoutes, functionName;
export 'src/devtools/backend/state_serializer.dart';
