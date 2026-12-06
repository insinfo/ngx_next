# source_maps (ported)

Origin: [`package:source_maps`](https://pub.dev/packages/source_maps) version 0.10.14, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed, except a file-level `// ignore_for_file: strict_raw_type` in `parser.dart` (this repository enables `strict-raw-types`).
