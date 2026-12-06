// The framework's view of wall-clock time. zone.js patches `Date.now` in
// Angular's `fakeAsync`; Dart cannot patch `DateTime.now`, so the runtime
// reads the time through [clockNowMillis], which a zone can override (the
// testing library's `fakeAsync` zone does).
import 'dart:async';

/// Zone value key of a `int Function()` returning the current time in
/// milliseconds since the epoch.
const Object clockZoneKey = #ngx.clock;

/// The current time in milliseconds since the epoch, as seen by the
/// current zone.
int clockNowMillis() {
  final clock = Zone.current[clockZoneKey];
  if (clock is int Function()) return clock();
  return DateTime.now().millisecondsSinceEpoch;
}
