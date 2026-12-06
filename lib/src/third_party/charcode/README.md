# charcode (ported)

Origin: [`package:charcode`](https://pub.dev/packages/charcode) version 1.4.0, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed.
