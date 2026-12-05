// Port of angular/packages/service-worker/config/testing/mock.ts.
import '../../sha1.dart';
import '../filesystem.dart';

/// An in-memory [Filesystem]; hashes are [sha1] of the (string) contents.
class MockFilesystem implements Filesystem {
  MockFilesystem(Map<String, String> files) {
    _files.addAll(files);
  }

  final Map<String, String> _files = {};

  @override
  Future<List<String>> list(String dir) async => [
        for (final path in _files.keys)
          if (path.startsWith(dir)) path,
      ];

  @override
  Future<String> read(String path) async => _files[path]!;

  @override
  Future<String> hash(String path) async => sha1(_files[path]!);

  @override
  Future<void> write(String path, String contents) async {
    _files[path] = contents;
  }
}

/// A [MockFilesystem] that records the maximum number of concurrent
/// [hash] operations.
class HashTrackingMockFilesystem extends MockFilesystem {
  HashTrackingMockFilesystem(super.files, {this.hashDelay = const Duration(milliseconds: 250)});

  /// Artificial delay of each hash operation.
  final Duration hashDelay;
  int maxConcurrentHashings = 0;
  int _concurrentHashings = 0;

  @override
  Future<String> hash(String path) async {
    _concurrentHashings += 1;
    if (_concurrentHashings > maxConcurrentHashings) maxConcurrentHashings = _concurrentHashings;
    await Future<void>.delayed(hashDelay);
    _concurrentHashings -= 1;
    return super.hash(path);
  }
}
