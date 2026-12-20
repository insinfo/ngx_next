// Port of angular/packages/platform-browser/src/dom/events/event_manager.ts
// and event_manager_plugin.ts.
// ignore_for_file: constant_identifier_names
import '../di/injector.dart';
import '../zone/ng_zone.dart' show NgZone;
import 'renderer.dart';

/// The plugins of the [EventManager] (Angular's `EVENT_MANAGER_PLUGINS`, a
/// multi token). See [provideEventManagerPlugins].
const InjectionToken<Object> EVENT_MANAGER_PLUGINS = InjectionToken<Object>('EventManagerPlugins');

/// Adds support for other event names in templates and host listeners
/// (Angular's `EventManagerPlugin`).
///
/// ```dart
/// /// `(click.once)="..."`
/// class OncePlugin extends EventManagerPlugin {
///   @override
///   bool supports(String eventName) => eventName.endsWith('.once');
///
///   @override
///   void Function() addEventListener(Object target, String eventName, void Function(DomEvent event) handler, [ListenerOptions? options]) {
///     late final void Function() remove;
///     return remove = manager.addEventListener(target, eventName.substring(0, eventName.length - 5), (event) {
///       remove();
///       handler(event);
///     });
///   }
/// }
/// ```
abstract class EventManagerPlugin {
  /// Set by the [EventManager].
  late EventManager manager;

  /// Whether this plugin handles [eventName].
  bool supports(String eventName);

  /// Listens to [eventName] on [target] (an element, or `'window'`,
  /// `'document'`, `'body'`). Returns a function that removes the listener.
  void Function() addEventListener(Object target, String eventName, void Function(DomEvent event) handler, [ListenerOptions? options]);
}

/// Adds event listeners through the [EventManagerPlugin]s (Angular's
/// `EventManager`). Available with [provideEventManagerPlugins].
///
/// Differences with Angular: the DOM events and the key events
/// (`keydown.enter`) are handled by the renderer, after the plugins, instead
/// of being plugins.
class EventManager {
  EventManager() : this.withPlugins(_injectPlugins(), inject<Renderer>(Renderer), inject<NgZone?>(NgZone, optional: true));

  EventManager.withPlugins(List<EventManagerPlugin> plugins, this._renderer, [this._zone])
      : _plugins = plugins.reversed.toList() {
    for (final plugin in plugins) {
      plugin.manager = this;
    }
  }

  static List<EventManagerPlugin> _injectPlugins() =>
      (inject<List<Object?>?>(EVENT_MANAGER_PLUGINS, optional: true) ?? const []).cast<EventManagerPlugin>().toList();

  /// The plugins provided last come first.
  final List<EventManagerPlugin> _plugins;
  final Renderer _renderer;
  final NgZone? _zone;
  final Map<String, EventManagerPlugin?> _pluginByEventName = {};

  /// Registers a handler, with the plugin that supports [eventName] or else
  /// as a DOM event. Returns a function that removes it.
  void Function() addEventListener(Object target, String eventName, void Function(DomEvent event) handler, [ListenerOptions? options]) {
    final plugin = pluginFor(eventName);
    return plugin == null
        ? _renderer.listen(target, eventName, handler, options)
        : plugin.addEventListener(target, eventName, handler, options);
  }

  /// The zone of the application, if it has one.
  NgZone? getZone() => _zone;

  /// The plugin that supports [eventName], or null for the events that the
  /// renderer handles.
  EventManagerPlugin? pluginFor(String eventName) => _pluginByEventName.putIfAbsent(eventName, () {
        for (final plugin in _plugins) {
          if (plugin.supports(eventName)) return plugin;
        }
        return null;
      });
}

/// Provides the [EventManager] with [plugins]. The last one that supports an
/// event handles it.
///
/// ```dart
/// bootstrapApplication(AppNgDef, providers: [provideEventManagerPlugins([OncePlugin.new])]);
/// ```
///
/// Angular always provides the `EventManager`; here applications without
/// plugins do not contain it.
List<Object> provideEventManagerPlugins(List<EventManagerPlugin Function()> plugins) => <Object>[
      const ClassProvider(EventManager, EventManager.new),
      for (final plugin in plugins) FactoryProvider(EVENT_MANAGER_PLUGINS, plugin, multi: true),
    ];
