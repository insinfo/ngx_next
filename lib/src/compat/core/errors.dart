// AngularDart DI errors (ngdart 8.0.0-dev.4 lib/src/di/errors.dart) and
// `TrackByFn`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/di/injector.dart' show NullInjectorError;

/// Thrown when a token has no provider (ngdart `NoProviderError`).
typedef NoProviderError = NullInjectorError;

/// Errors of dependency injection (ngdart `InjectionError`, whose only
/// subclass is [NoProviderError]).
typedef InjectionError = NullInjectorError;

/// A `ngForTrackBy` function (ngdart `TrackByFn`).
typedef TrackByFn = Object? Function(int index, dynamic item);
