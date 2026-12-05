import * as path from 'node:path';
import * as vscode from 'vscode';

export const EXTENSION_ID = 'ngx.ngx-language-service';
export const COMPLETION_COMMAND = 'vscode.executeCompletionItemProvider';
export const HOVER_COMMAND = 'vscode.executeHoverProvider';
export const DEFINITION_COMMAND = 'vscode.executeDefinitionProvider';

function workspaceRoot(): string {
  const folder = vscode.workspace.workspaceFolders?.[0];
  if (!folder) throw new Error('the e2e tests need test-workspace/ opened');
  return folder.uri.fsPath;
}

export const APP_COMPONENT = () => path.join(workspaceRoot(), 'lib', 'app_component.dart');
export const FOO_COMPONENT = () => path.join(workspaceRoot(), 'lib', 'foo_component.dart');
export const FOO_TEMPLATE = () => path.join(workspaceRoot(), 'lib', 'foo.html');

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/**
 * Calls [fn] until [accept] holds for its result (the language server starts
 * with `dart run`, which may compile first, so early requests can be empty).
 */
export async function poll<T>(fn: () => Thenable<T> | Promise<T>, accept: (value: T) => boolean, timeout = 90_000): Promise<T> {
  const deadline = Date.now() + timeout;
  let last: T | undefined;
  for (;;) {
    last = await fn();
    if (accept(last)) return last;
    if (Date.now() > deadline) {
      throw new Error(`condition not met within ${timeout}ms; last value: ${JSON.stringify(last)}`);
    }
    await sleep(500);
  }
}

/** Opens [file] in an editor once the extension is active. */
export async function activate(file: string): Promise<vscode.TextEditor> {
  const extension = vscode.extensions.getExtension(EXTENSION_ID);
  if (!extension) throw new Error(`${EXTENSION_ID} is not installed in the test instance`);
  const editor = await vscode.window.showTextDocument(vscode.Uri.file(file));
  await extension.activate();
  return editor;
}

export function hoverText(hovers: vscode.Hover[] | undefined): string {
  return (hovers ?? [])
    .flatMap((h) => h.contents)
    .map((c) => (typeof c === 'string' ? c : c.value))
    .join('\n');
}

/** Definition results are Location or LocationLink depending on the provider. */
export function toLocation(def: vscode.Location | vscode.LocationLink): {path: string; range: vscode.Range} {
  return 'targetUri' in def
    ? {path: def.targetUri.fsPath, range: def.targetSelectionRange ?? def.targetRange}
    : {path: def.uri.fsPath, range: def.range};
}
