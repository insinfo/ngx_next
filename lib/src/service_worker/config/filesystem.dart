// Port of angular/packages/service-worker/config/src/filesystem.ts.

/// An abstraction over a virtual file system used to enable testing and
/// operation of the config generator in different environments.
///
/// Paths are absolute, `/`-separated and relative to the root of the build
/// output (e.g. `/index.html`, `/assets/logo.png`).
abstract class Filesystem {
  /// All files (recursively) under [dir].
  Future<List<String>> list(String dir);

  /// The contents of [file] as text.
  Future<String> read(String file);

  /// The SHA-1 of the contents of [file] (lowercase hex).
  Future<String> hash(String file);

  /// Writes [contents] to [file].
  Future<void> write(String file, String contents);
}
