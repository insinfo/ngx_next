// The performance panel of the browser, outside of a browser: there is none.

bool devToolsConnected() => false;

/// Adds a mark, or the entry from the mark `start` until now, to the recorded
/// profile.
void timeStamp(String label, {String? start, String? trackName, String? color, Map<String, String>? detail}) {}
