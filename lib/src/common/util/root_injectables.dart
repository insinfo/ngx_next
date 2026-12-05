// Angular declares some services `providedIn: 'root'` through a static `ɵprov`
// (IterableDiffers, KeyValueDiffers) or `@Service({factory})`
// (NgLocalization). ngx_next resolves such services through
// `injectableRegistry`, which the ngx compiler fills for `@Injectable`
// classes; these framework classes register themselves on first use instead.
import '../../core/di/injector.dart';

/// Registers [def] as a root injectable (unless something else already
/// registered its token) and injects it from the current injection context.
T injectProvidedInRoot<T>(InjectableDef<T> def, {bool optional = false, bool self = false, bool skipSelf = false, bool host = false}) {
  injectableRegistry.putIfAbsent(def.token, () => def);
  return inject<T>(def.token, optional: optional, self: self, skipSelf: skipSelf, host: host);
}
