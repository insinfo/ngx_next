// Entry point of the ngx_next side of benchmark/three_way (compiled by
// `ngx build` with dart2js, and by dartforge-jsprod): bootstraps the
// js-framework-benchmark app into <js-bench> (the first render that the
// cold-load measurement waits for), then publishes the harness of
// lib/bench.dart. The Angular side is angular_app/src/main.ts.
import 'package:ngx_next/browser.dart';
import 'package:three_way_bench/bench.dart';
import 'package:three_way_bench/components.ngx.dart';

Future<void> main() async {
  await bootstrapApplication(JsBenchmarkAppNgDef);
  installBench('ngx_next');
}
