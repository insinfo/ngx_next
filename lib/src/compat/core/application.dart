// The services of an AngularDart application (ngdart 8.0.0-dev.4
// lib/src/bootstrap/modules.dart `minimalApp()` and lib/src/bootstrap/run.dart
// `appInjector`) on top of an ngx_next application, shared by `runApp`
// (bootstrap.dart, browser) and ngtest's `NgTestBed` (../testing, any test
// platform).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// AngularDart applications run with zone-based change detection (every task
// of the Angular zone ends with an application tick). Their errors go to the
// `ExceptionHandler` of the user's injector and, as in ngdart (where change
// detection runs guarded by the zone), to `NgZone.onUncaughtError`.
library;

import '../../common/i18n/locale_data.dart' show LOCALE_ID;
import '../../core/application_ref.dart' show ApplicationRef;
import '../../core/di/injector.dart' as core;
import '../../core/view/view.dart' show ErrorHandler;
import '../../core/zone/ng_zone.dart' as ngzone show NgZone;
import '../../core/zone/ng_zone_scheduling.dart'
    show PROVIDED_NG_ZONE, ZONE_ONLY_CHANGE_DETECTION, internalProvideZoneChangeDetection, provideZoneChangeDetection;
import 'application_tokens.dart';
import 'di.dart';
import 'linker.dart' show ComponentLoader, applicationInjector;
import 'pipe_locale.dart';
import 'zone.dart';

/// The application providers of an AngularDart application, added to the
/// platform's: zone-based change detection (with the zone [ngZoneFactory]
/// creates, if given), `appId`, `ComponentLoader`, `ExceptionHandler` and
/// the error handler routing the application's errors (see
/// [createUserInjector]).
List<Object> compatApplicationProviders({ngzone.NgZone Function()? ngZoneFactory}) => [
      if (ngZoneFactory == null)
        provideZoneChangeDetection()
      else ...[
        const core.ValueProvider(PROVIDED_NG_ZONE, true),
        ...internalProvideZoneChangeDetection(ngZoneFactory: ngZoneFactory),
      ],
      // ngdart checks the application only when its zone stabilizes:
      // `markForCheck` and the other notifications from outside the zone do
      // not schedule change detection.
      const core.ValueProvider(ZONE_ONLY_CHANGE_DETECTION, true),
      // ngdart's `minimalApp()`.
      core.ValueProvider(appId, _randomAppId()),
      const core.ValueProvider(ComponentLoader, ComponentLoader()),
      const core.ValueProvider(ExceptionHandler, ExceptionHandler()),
      core.FactoryProvider(ErrorHandler, () => _ExceptionHandlerBridge(core.inject<ngzone.NgZone>(ngzone.NgZone))),
    ];

/// Creates the user's injector of [app] (`createInjector` of `runApp`, the
/// `rootInjector` of `NgTestBed`; usually a generated `<name>$Injector`)
/// under the application's injector, in the application's zone, and routes
/// the application's errors to its `ExceptionHandler`.
Injector createUserInjector(ApplicationRef app, InjectorFactory createInjector) {
  final zone = app.injector.get<ngzone.NgZone>(ngzone.NgZone);
  final injector = zone.run(() => createInjector(compatInjector(app.injector)));
  final bridge = app.errorHandler;
  if (bridge is _ExceptionHandlerBridge) bridge.injector = injector;
  applicationInjector = app.injector;
  applicationLocale = injector.get(LOCALE_ID, null) as String?;
  return injector;
}

/// The ngx_next `ErrorHandler` of AngularDart applications: reports to the
/// `ExceptionHandler` of the user's injector (which may replace it), then to
/// the listeners of `NgZone.onUncaughtError`.
class _ExceptionHandlerBridge extends ErrorHandler {
  _ExceptionHandlerBridge(this._zone) {
    registerApplicationZone(_zone);
  }

  final ngzone.NgZone _zone;
  Injector? injector;

  @override
  void handleError(Object error, [StackTrace? stackTrace]) {
    final handler = injector?.get(ExceptionHandler, null) as ExceptionHandler? ?? const ExceptionHandler();
    try {
      handler(error, stackTrace);
    } finally {
      reportApplicationError(_zone, error, stackTrace);
    }
  }
}

String _randomAppId() {
  final random = DateTime.now().microsecondsSinceEpoch;
  final codes = [for (var i = 0; i < 3; i++) 97 + (random >> (i * 5)) % 26];
  return String.fromCharCodes(codes);
}
