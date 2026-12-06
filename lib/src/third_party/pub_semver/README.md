# pub_semver (ported)

Origin: [`package:pub_semver`](https://pub.dev/packages/pub_semver) version 2.2.1, by the Dart project
authors, under the license in [LICENSE](LICENSE).

It is vendored here because ngx_next has no runtime dependencies besides
`package:web`, and the Sass port in [`../sass`](../sass) needs it.

Changes: Only the `lib/` sources reachable from the Sass port are kept. `package:` imports were rewritten to relative imports of the sibling ported packages; nothing else was changed.
