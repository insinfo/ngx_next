// Registration of the `providedIn` defaults of the location services
// (Angular declares them with `ɵprov` / `@Injectable({providedIn})`).
import '../../core/di/injector.dart';
import 'location.dart';
import 'location_strategy.dart';
import 'platform_defaults_vm.dart' if (dart.library.js_interop) 'platform_defaults_web.dart';
import 'platform_location.dart';
import 'viewport_scroller.dart';

bool _registered = false;

/// Registers the default providers of the location services, as Angular's
/// `providedIn` metadata does:
///
/// * [PlatformLocation] (`'platform'`): `BrowserPlatformLocation` in the
///   browser, `ServerPlatformLocation` (fed from `INITIAL_URL`) elsewhere.
/// * [LocationStrategy] (`'root'`): [PathLocationStrategy].
/// * [Location] (`'root'`).
/// * [ViewportScroller] (`'root'`): `BrowserViewportScroller` in the
///   browser, [NullViewportScroller] elsewhere.
///
/// Called by `provideRouter`; idempotent.
// TODO(core): the ngx compiler registers `@Injectable` classes of
// applications; hand-written framework services need an equivalent
// (e.g. registration by the platform bootstrap).
void ensureLocationInjectables() {
  if (_registered) return;
  _registered = true;
  registerInjectable(InjectableDef<PlatformLocation>(
      token: PlatformLocation, factory: createDefaultPlatformLocation, providedIn: 'platform'));
  registerInjectable(InjectableDef<LocationStrategy>(token: LocationStrategy, factory: PathLocationStrategy.fromInjector));
  registerInjectable(InjectableDef<Location>(token: Location, factory: Location.fromInjector));
  registerInjectable(InjectableDef<ViewportScroller>(token: ViewportScroller, factory: createDefaultViewportScroller));
}
