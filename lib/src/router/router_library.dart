// The ngx_next port of `@angular/router` (Angular v22), as one library made
// of parts so that router internals (Angular's `ɵ`-prefixed members and
// module-private functions) can be shared without being public API.
//
// The public API is exported by `package:ngx_next/router.dart`.
// ignore_for_file: constant_identifier_names, non_constant_identifier_names
library;

import 'dart:async';

import '../common/util/console.dart' show consoleError;
import '../common/errors.dart' show RuntimeError, formatRuntimeError;
import '../common/location/injectables.dart';
import '../common/location/location.dart';
import '../common/location/location_strategy.dart';
import '../common/location/platform_location.dart';
import '../common/location/server_platform_location.dart';
import '../common/location/subject.dart';
import '../common/location/url_parts.dart';
import '../common/location/viewport_scroller.dart';
import '../common/navigation/navigation_adapter_for_location.dart';
import '../common/navigation/platform_navigation.dart';
import '../core/di/chained_injector.dart' show LinkedInjector;
import '../core/application_ref.dart';
import '../core/authoring.dart';
import '../core/di/injector.dart';
import '../core/hydration/tokens.dart' show IS_ENABLED_BLOCKING_INITIAL_NAVIGATION, IS_HYDRATION_DOM_REUSE_ENABLED;
import '../core/metadata.dart';
import '../core/resource/from_snapshots.dart';
import '../core/resource/resource.dart';
import '../core/render/dom_adapter.dart';
import '../core/render/renderer.dart';
import '../core/signals/signals.dart';
import '../core/render/after_render.dart' show AfterRenderPhase, afterNextRender;
import '../core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import '../core/view/control_flow.dart' show ViewContainerRef;
import '../core/view/js_semantics.dart' show truthy;
import '../core/view/query.dart' show ContentChildren, QueryList;
import '../core/view/view.dart';
import '../platform/server/render.dart' show BEFORE_APP_SERIALIZED;
import '../seo/meta.dart' show Title;
import 'platform/dom_stub.dart' if (dart.library.js_interop) 'platform/dom_web.dart';

part 'abort.dart';
part 'check_guards.dart';
part 'collection.dart';
part 'components/empty_outlet.dart';
part 'create_url_tree.dart';
part 'directives/router_link.dart';
part 'directives/router_link_active.dart';
part 'directives/router_outlet.dart';
part 'events.dart';
part 'injectables.dart';
part 'models.dart';
part 'navigation_state_manager.dart';
part 'navigation_transition.dart';
part 'provide_router.dart';
part 'recognize.dart';
part 'router.dart';
part 'router_config.dart';
part 'router_error_boundary.dart';
part 'router_outlet_context.dart';
part 'router_preloader.dart';
part 'router_resource.dart';
part 'router_scroller.dart';
part 'router_state.dart';
part 'server_routing.dart';
part 'shared.dart';
part 'tree.dart';
part 'url_tree.dart';
part 'view_transition.dart';
