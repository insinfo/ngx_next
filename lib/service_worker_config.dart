/// The `ngsw.json` generator: port of `@angular/service-worker/config`.
///
/// ```dart
/// final generator = Generator(myFilesystem, '/');
/// final control = await generator.process(Config.fromJson(jsonDecode(configText)));
/// await myFilesystem.write('/ngsw.json', stringifyControl(control));
/// ```
///
/// `ngx ngsw-config <outputDir> [ngsw-config.json] [baseHref]` runs it on a
/// build output directory.
library;

export 'src/service_worker/config/duration.dart' show parseDurationToMs;
export 'src/service_worker/config/filesystem.dart';
export 'src/service_worker/config/generator.dart' show Generator, processNavigationUrls, stringifyControl;
export 'src/service_worker/config/glob.dart' show globToRegex;
export 'src/service_worker/config/in.dart';
