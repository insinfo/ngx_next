// Port of angular/packages/core/src/application/application_config.ts.

/// The configuration of an application:
///
/// ```dart
/// const appConfig = ApplicationConfig(providers: [...]);
/// bootstrapApplication(AppNgDef, providers: appConfig.providers);
/// ```
class ApplicationConfig {
  const ApplicationConfig({this.providers = const []});

  /// Available to the root component and all its children.
  final List<Object> providers;
}

/// Merges [configs] from left to right: the last providers of a token win.
ApplicationConfig mergeApplicationConfig(List<ApplicationConfig> configs) =>
    ApplicationConfig(providers: [for (final c in configs) ...c.providers]);
