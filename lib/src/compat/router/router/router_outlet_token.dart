// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/router/router_outlet_token.dart`
// (AngularDart router).

import '../directives/router_outlet_directive.dart';

/// **INTERNAL ONLY**: An injected token to access [RouterOutlet]s.
///
/// The [Router] will inject a new token with each [Component] created. The
/// angular component will initialize and it's [RouterOutlet] will also
/// initialize. The RouterOutlet's constructor will then attach itself to the
/// token, enabling the Router to have a point to the RouterOutlet.
class RouterOutletToken {
  RouterOutlet? routerOutlet;
}
