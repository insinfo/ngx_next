// Port of `provideBrowserGlobalErrorListeners` (angular/packages/core/src/
// error_handler.ts).
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/application_ref.dart' show INTERNAL_APPLICATION_ERROR_HANDLER;
import '../../core/di/injector.dart';
import '../../core/view/view.dart' show ErrorHandler;

/// Sends the errors nobody handled (the window's `error` and
/// `unhandledrejection` events) to the application's [ErrorHandler].
EnvironmentProviders provideBrowserGlobalErrorListeners() => provideEnvironmentInitializer(() {
      final internal = inject<void Function(Object, StackTrace?)?>(INTERNAL_APPLICATION_ERROR_HANDLER, optional: true);
      final injector = inject<EnvironmentInjector>(EnvironmentInjector);
      void handle(Object error) {
        if (internal != null) return internal(error, null);
        (injector.get<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler()).handleError(error);
      }

      final rejectionListener = ((web.PromiseRejectionEvent e) {
        handle(e.reason ?? 'Unhandled promise rejection');
        e.preventDefault();
      }).toJS;
      final errorListener = ((web.ErrorEvent e) {
        handle(e.error ?? StateError('An ErrorEvent with no error occurred: ${e.message}'));
        e.preventDefault();
      }).toJS;
      // No zone needs to know about these listeners.
      Zone.root.run(() {
        web.window
          ..addEventListener('unhandledrejection', rejectionListener)
          ..addEventListener('error', errorListener);
      });
      inject<DestroyRef>(DestroyRef).onDestroy(() {
        web.window
          ..removeEventListener('error', errorListener)
          ..removeEventListener('unhandledrejection', rejectionListener);
      });
    });
