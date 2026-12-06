// AngularDart application tokens (ngdart 8.0.0-dev.4
// lib/src/core/application_tokens.dart).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import '../../core/di/injector.dart' as core;

/// A random 3 letter application id (ngdart `appId`), used to scope the
/// styles of the application.
const appId = core.InjectionToken<String>('appId');
