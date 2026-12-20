// Testing utilities of the location services (Angular's
// `@angular/common/testing` location part).
import '../../../core/di/injector.dart';
import '../location.dart';
import '../location_strategy.dart';
import 'mock_location_strategy.dart';
import 'spy_location.dart';

export '../../navigation/testing/fake_navigation.dart';
export 'mock_location_strategy.dart';
export 'mock_platform_location.dart';
export 'spy_location.dart';

/// Returns mock providers for the [Location] and [LocationStrategy] classes.
/// The mocks are helpful in tests to fire simulated location events
/// (Angular's `provideLocationMocks`).
List<Object> provideLocationMocks() => const <Object>[
      ClassProvider(Location, SpyLocation.new),
      ClassProvider(LocationStrategy, MockLocationStrategy.new),
    ];
