/**
 * Tokenizes the cases in cases.ts with the extension's grammars, injected
 * exactly as VS Code injects them (from the `injectTo` lists in package.json),
 * on top of small stand-in grammars for Dart, HTML and CSS (grammars/).
 *
 *   npm run test:syntaxes
 */

import * as assert from 'node:assert';
import * as fs from 'node:fs';
import * as path from 'node:path';
import * as oniguruma from 'vscode-oniguruma';
import * as vsctm from 'vscode-textmate';

import {cases, Expectation, GrammarCase} from './cases';

/** editors/vscode (this file runs from out/test/syntaxes). */
const extensionRoot = path.resolve(__dirname, '../../..');
const standIns = path.join(extensionRoot, 'test/syntaxes/grammars');

interface GrammarContribution {
  path: string;
  scopeName: string;
  injectTo?: string[];
}

function loadContributions(): {paths: Map<string, string>; injections: Map<string, string[]>} {
  const manifest = JSON.parse(fs.readFileSync(path.join(extensionRoot, 'package.json'), 'utf8'));
  const grammars: GrammarContribution[] = manifest.contributes.grammars;
  const paths = new Map<string, string>();
  const injections = new Map<string, string[]>();
  for (const g of grammars) {
    paths.set(g.scopeName, path.join(extensionRoot, g.path));
    for (const target of g.injectTo ?? []) {
      injections.set(target, [...(injections.get(target) ?? []), g.scopeName]);
    }
  }
  for (const file of fs.readdirSync(standIns)) {
    const grammarPath = path.join(standIns, file);
    const scopeName = JSON.parse(fs.readFileSync(grammarPath, 'utf8')).scopeName as string;
    paths.set(scopeName, grammarPath);
  }
  return {paths, injections};
}

async function createRegistry(): Promise<vsctm.Registry> {
  const bytes = fs.readFileSync(require.resolve('vscode-oniguruma/release/onig.wasm'));
  await oniguruma.loadWASM(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
  const onigLib: Promise<vsctm.IOnigLib> = Promise.resolve({
    createOnigScanner: (patterns: string[]) => new oniguruma.OnigScanner(patterns),
    createOnigString: (s: string) => new oniguruma.OnigString(s),
  });
  const {paths, injections} = loadContributions();
  return new vsctm.Registry({
    onigLib,
    loadGrammar: async (scopeName) => {
      const grammarPath = paths.get(scopeName);
      if (!grammarPath) {
        return null;
      }
      return vsctm.parseRawGrammar(fs.readFileSync(grammarPath, 'utf8'), grammarPath);
    },
    getInjections: (scopeName) => injections.get(scopeName),
  });
}

interface LineTokens {
  line: string;
  tokens: vsctm.IToken[];
}

function tokenize(grammar: vsctm.IGrammar, source: string): LineTokens[] {
  let ruleStack = vsctm.INITIAL;
  return source.split('\n').map((line) => {
    const result = grammar.tokenizeLine(line, ruleStack);
    ruleStack = result.ruleStack;
    return {line, tokens: result.tokens};
  });
}

/** Scopes of the token at the first character of the n-th match of `text`. */
function scopesAt(lines: LineTokens[], text: string, occurrence: number): string[] {
  let seen = 0;
  for (const {line, tokens} of lines) {
    let from = 0;
    for (;;) {
      const column = line.indexOf(text, from);
      if (column < 0) break;
      if (seen++ === occurrence) {
        const token = tokens.find((t) => t.startIndex <= column && column < t.endIndex);
        assert.ok(token, `no token at "${text}"`);
        return token.scopes;
      }
      from = column + 1;
    }
  }
  throw new Error(`"${text}" (occurrence ${occurrence}) not found in the source`);
}

function check(lines: LineTokens[], expectation: Expectation): string | null {
  const scopes = scopesAt(lines, expectation.text, expectation.occurrence ?? 0);
  const joined = scopes.join(' ');
  for (const scope of expectation.has ?? []) {
    if (!scopes.some((s) => s === scope || s.split(' ').includes(scope))) {
      return `"${expectation.text}" should have scope ${scope}; has: ${joined}`;
    }
  }
  for (const scope of expectation.lacks ?? []) {
    if (scopes.some((s) => s === scope || s.split(' ').includes(scope) || s.startsWith(`${scope}.`))) {
      return `"${expectation.text}" should not have scope ${scope}; has: ${joined}`;
    }
  }
  return null;
}

async function run(selected: GrammarCase[]): Promise<number> {
  const registry = await createRegistry();
  const grammar = await registry.loadGrammar('source.dart');
  assert.ok(grammar, 'source.dart stand-in grammar not found');
  let failures = 0;
  for (const testCase of selected) {
    const lines = tokenize(grammar, testCase.source);
    const errors = testCase.expect.map((e) => check(lines, e)).filter((e): e is string => e !== null);
    if (errors.length === 0) {
      console.log(`ok   ${testCase.name}`);
    } else {
      failures++;
      console.log(`FAIL ${testCase.name}`);
      for (const error of errors) console.log(`     ${error}`);
    }
  }
  console.log(`${selected.length - failures}/${selected.length} grammar cases passed`);
  return failures;
}

run(cases).then(
  (failures) => process.exit(failures === 0 ? 0 : 1),
  (err) => {
    console.error(err);
    process.exit(1);
  },
);
