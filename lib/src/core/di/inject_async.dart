// Port of angular/packages/core/src/di/inject_async.ts.
import 'dart:async';

import '../defer/application_triggers.dart';
import 'injector.dart';

/// Injects a dependency that is loaded lazily, with a deferred import:
///
/// ```dart
/// import 'report.ngx.dart' deferred as report;
///
/// class Page {
///   final reports = injectAsync<ReportService>(() async {
///     await report.loadLibrary();
///     return report.ReportServiceNgInjectable;
///   });
///
///   Future<void> print() async => (await reports()).print();
/// }
/// ```
///
/// [loader] returns the token of the dependency or, for an `@Injectable`
/// class of a deferred library, its generated definition. It is called once,
/// on the first call of the returned function or when [prefetch] completes
/// (for example [onIdle]).
Future<T> Function() injectAsync<T>(Future<Object> Function() loader, {Future<void> Function()? prefetch}) {
  final injector = inject<Injector>(Injector);
  Future<Object>? loaded;
  Future<Object> load() => loaded ??= loader();
  if (prefetch != null) {
    // A failed prefetch is reported when the dependency is requested.
    prefetch().then<void>((_) async => load()).ignore();
  }
  return () async {
    final token = await load();
    if (token is InjectableDef<Object?>) {
      registerInjectable(token);
      return injector.get<T>(token.token);
    }
    return injector.get<T>(token);
  };
}

/// A prefetch trigger of [injectAsync] completing when the browser is idle
/// (see `IdleService`), after at most [timeout] milliseconds.
Future<void> onIdle({int? timeout}) {
  final completer = Completer<void>();
  deferTriggersOf(inject<Injector>(Injector)).onIdle(completer.complete, timeout: timeout);
  return completer.future;
}
