# collection (ported)

Origin: [`package:collection`](https://pub.dev/packages/collection) version 1.19.1, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) and the `package:ngtest`
port in [`../../compat/testing`](../../compat/testing) (`PriorityQueue`) need it.

Changes: Only the `lib/` sources reachable from the Sass port, and `priority_queue.dart`, are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed, except: `collection.dart` only exports the libraries the ports use (`equality`, `functions`, `iterable_extensions`, `priority_queue`, `queue_list`, `unmodifiable_wrappers`, `wrappers`), the unused libraries were removed, and four files got a file-level `// ignore_for_file: strict_raw_type` (this repository enables `strict-raw-types`).
