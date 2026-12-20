// Port of angular/packages/core/src/application/tracing.ts.
//
// ignore_for_file: constant_identifier_names
import 'di/injector.dart';
import 'render/renderer.dart' show DomEvent;

/// Actions that are traced (Angular's `TracingAction`).
enum TracingAction { changeDetection, afterNextRender }

/// A single tracing snapshot: the context an action must run in.
abstract interface class TracingSnapshot {
  /// Runs [fn] in the context of this snapshot and returns its result.
  T run<T>(TracingAction action, T Function() fn);

  /// Disposes the snapshot, which will not be run again.
  void dispose();
}

/// Links the work scheduled by the framework to the operation that caused it
/// (Angular's internal `TracingService`). Provide one with [TRACING_SERVICE].
abstract class TracingService {
  const TracingService();

  /// Takes a snapshot of the current context, stored by the framework and
  /// used when the work scheduled now runs. [linkedSnapshot] is the snapshot
  /// this one replaces, if any: implementations may return it.
  TracingSnapshot snapshot(TracingSnapshot? linkedSnapshot);

  /// Returns [fn] bound to the current context (Angular's `propagate`).
  void Function(E) propagate<E>(void Function(E event) fn) => fn;

  /// Wraps a listener bound by the framework: returns the handler to bind
  /// to [eventName] on [element] instead of [handler]. [element] is the
  /// native target, or `'window'`, `'document'` or `'body'`.
  void Function(DomEvent) wrapEventListener(Object element, String eventName, void Function(DomEvent event) handler) =>
      handler;

  /// Traces the creation of a component instance: [fn] creates it and its
  /// result must be returned. [className] is the name of the component
  /// (minified in production builds).
  T componentCreate<T>(String? className, T Function() fn) => fn();
}

/// The optional [TracingService] of the application.
const InjectionToken<TracingService> TRACING_SERVICE = InjectionToken<TracingService>('TracingService');
