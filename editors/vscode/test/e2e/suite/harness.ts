/**
 * A minimal test harness for the e2e suite (VS Code loads suite/index.js and
 * awaits its `run()`), so the extension needs no test framework dependency.
 */

type Body = () => Promise<void> | void;

interface Test {
  name: string;
  body: Body;
  timeout: number;
}

interface Suite {
  name: string;
  beforeAll: Body[];
  tests: Test[];
}

const suites: Suite[] = [];
let current: Suite | undefined;

export function suite(name: string, define: () => void): void {
  current = {name, beforeAll: [], tests: []};
  suites.push(current);
  define();
  current = undefined;
}

export function beforeAll(body: Body): void {
  if (!current) throw new Error('beforeAll() outside suite()');
  current.beforeAll.push(body);
}

export function test(name: string, body: Body, timeout = 120_000): void {
  if (!current) throw new Error('test() outside suite()');
  current.tests.push({name, body, timeout});
}

async function withTimeout(body: Body, timeout: number): Promise<void> {
  let timer: NodeJS.Timeout | undefined;
  try {
    await Promise.race([
      Promise.resolve().then(body),
      new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new Error(`timed out after ${timeout}ms`)), timeout);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

/** Runs the registered suites in order; returns the number of failures. */
export async function runRegisteredTests(): Promise<number> {
  let failures = 0;
  let passed = 0;
  for (const s of suites) {
    console.log(s.name);
    try {
      for (const hook of s.beforeAll) await withTimeout(hook, 180_000);
    } catch (err) {
      failures += s.tests.length;
      console.log(`  FAIL beforeAll: ${err instanceof Error ? (err.stack ?? err.message) : err}`);
      continue;
    }
    for (const t of s.tests) {
      try {
        await withTimeout(t.body, t.timeout);
        passed++;
        console.log(`  ok   ${t.name}`);
      } catch (err) {
        failures++;
        console.log(`  FAIL ${t.name}\n       ${err instanceof Error ? (err.stack ?? err.message) : err}`);
      }
    }
  }
  console.log(`${passed} passed, ${failures} failed`);
  return failures;
}
