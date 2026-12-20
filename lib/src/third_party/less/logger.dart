// Port of less.js `lib/less/logger.js`. Apache License 2.0, see LICENSE.
//
// Upstream has one logger for the process, to which listeners are added; here
// it is given with the options of a compilation. Without one, the messages are
// not even built.

abstract interface class LessLogger {
  void warn(String message);
  void info(String message);
}
