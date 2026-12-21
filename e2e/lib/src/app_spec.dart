import 'build.dart';
import 'server.dart';
import 'ui.dart';

/// A scripted user flow. Each flow runs in a fresh browser context.
class Flow {
  const Flow(this.name, this.run, {this.modes, this.angular = true, this.prerendered = false});

  final String name;
  final Future<void> Function(FlowContext ctx) run;

  /// The modes the flow runs in (null: all but [Mode.serverI18n], whose pages
  /// are those of a locale, in `/<locale>/`).
  final Set<Mode>? modes;

  /// Whether the flow also runs against the Angular reference app.
  final bool angular;

  /// Whether the flow starts on a prerendered page: in the SSG variant, its
  /// hydration is checked as that of the SSR and server variants (whose
  /// pages are all rendered by the server).
  final bool prerendered;
}

/// What a flow gets: the [Ui], and what it needs to check the build.
class FlowContext {
  FlowContext(this.ui, {required this.variant, required this.requests});

  final Ui ui;

  /// Null for the Angular reference app.
  final Variant? variant;

  /// Paths the app server has served so far.
  final List<String> Function() requests;

  bool get isAngular => variant == null;
}

/// A difference between the ngx_next and the Angular rendering that is
/// intended (documented), not a bug: DOM diff lines matching [line] in the
/// steps matching [step] are not reported.
class KnownDifference {
  const KnownDifference(this.step, this.line, this.reason, {this.bug = false});
  final RegExp step;
  final RegExp line;
  final String reason;

  /// An ngx_next bug with a failing test (reported as such), rather than an
  /// intended difference.
  final bool bug;
}

/// A screenshot difference between a variant and the golden that is
/// understood: up to [maxRatio] differing pixels are accepted in the steps
/// matching [step] of [mode], and reported with [reason].
class KnownVariantDifference {
  const KnownVariantDifference(this.mode, this.step, this.maxRatio, this.reason, {this.bug = false});
  final Mode mode;
  final RegExp step;
  final double maxRatio;
  final String reason;
  final bool bug;
}

/// An e2e app: `e2e/apps/<name>/` (an ngx_next package) and, optionally,
/// `e2e/angular_ref/<name>/` (the same app in Angular).
class AppSpec {
  const AppSpec(
    this.name, {
    required this.flows,
    this.api,
    this.angularRef = false,
    this.knownAngularDifferences = const [],
    this.expectedConsole = const [],
    this.defines = const [],
    this.ngxBuildArgs = const [],
    this.variants,
    this.hydrationAllowedNew = const [],
    this.knownVariantDifferences = const [],
    this.ssg = false,
    this.server = false,
    this.serverI18n = false,
  });

  /// Whether the app has the localized server variant (a `server-i18n`
  /// configuration in its ngx.json).
  final bool serverI18n;

  /// Whether the app has the server variant (a `server` configuration in its
  /// ngx.json: `lib/main.server.dart`, `outputMode: "server"` and the
  /// `ssr.entry` of its server).
  final bool server;

  /// Whether the app has the SSG variant (a `lib/main.server.dart`).
  final bool ssg;

  final List<KnownVariantDifference> knownVariantDifferences;

  final String name;
  final List<Flow> flows;
  /// Creates the app's `/api` backend; called for every flow, so each flow
  /// starts from the same data.
  final ApiHandler Function()? api;
  final bool angularRef;
  final List<KnownDifference> knownAngularDifferences;

  /// Console messages the app logs on purpose (e.g. an HTTP error it shows).
  final List<RegExp> expectedConsole;

  /// `-D` defines of every compilation (e.g. `ngx.locale=fr`).
  final List<String> defines;
  final List<String> ngxBuildArgs;

  /// The variants the app supports (null: all).
  final List<Variant>? variants;

  /// Nodes (as described by the hydration report) a hydrated page may
  /// create, e.g. client-only content.
  final List<RegExp> hydrationAllowedNew;
}
