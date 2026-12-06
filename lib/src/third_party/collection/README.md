# collection (ported)

Origin: [`package:collection`](https://pub.dev/packages/collection) version 1.19.1, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed, except: `collection.dart` only exports the libraries the Sass port uses (`equality`, `functions`, `iterable_extensions`, `queue_list`, `unmodifiable_wrappers`, `wrappers`), the unused libraries were removed, and four files got a file-level `// ignore_for_file: strict_raw_type` (this repository enables `strict-raw-types`).
