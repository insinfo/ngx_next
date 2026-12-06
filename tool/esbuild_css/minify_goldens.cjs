// Regenerates the `expected` outputs of
// test/third_party/esbuild_css/fixtures/minify_goldens.json with esbuild
// (`buildSync` with bundle, minify, target esnext and external `*`, as the
// Angular CLI bundles a stylesheet). Run from the ngx_next checkout:
//
//   node tool/esbuild_css/minify_goldens.cjs <dir of the esbuild 0.28.2 npm package>
const esbuild = require(require('path').resolve(process.argv[2]));
const fs = require('fs');
const file = 'test/third_party/esbuild_css/fixtures/minify_goldens.json';
const cases = JSON.parse(fs.readFileSync(file, 'utf8'));
for (const c of cases) {
  const r = esbuild.buildSync({stdin: {contents: c.input, loader: 'css', sourcefile: 'input.css'}, bundle: true,
    minify: true, write: false, target: 'esnext', external: ['*'], logLevel: 'silent', outfile: 'out.css'});
  c.expected = r.outputFiles[0].text;
}
fs.writeFileSync(file, JSON.stringify(cases, null, 1) + '\n');
console.log(`esbuild ${esbuild.version}: ${cases.length} goldens`);
