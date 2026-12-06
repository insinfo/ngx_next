# meta (ported)

Origin: [`package:meta`](https://pub.dev/packages/meta) version 1.17.0, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed. The annotations are inert here (the analyzer only recognizes the ones from `package:meta`); they are kept so the ported code stays unchanged.
