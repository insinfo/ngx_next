// Port of angular/packages/core/src/hydration/cache.ts.
import '../di/injector.dart';
import '../transfer_state.dart';

/// State of the transfer cache (Angular's `CacheState`).
final class CacheState {
  CacheState({this.isActive = false, this.getTransferState});

  /// Whether cached values may be used: true from bootstrap until the
  /// application is first stable.
  bool isActive;

  /// Set by hydration, so that apps without it do not retain
  /// [TransferState].
  final TransferState? Function(Injector injector)? getTransferState;
}

/// Determines whether the transfer cache is used, for example by resources
/// with an `id` (Angular's `ɵCACHE_ACTIVE`).
// ignore: constant_identifier_names
const InjectionToken<CacheState> CACHE_ACTIVE = InjectionToken<CacheState>('STATE_CACHE_ACTIVE');
