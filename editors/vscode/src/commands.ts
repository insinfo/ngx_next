/**
 * Commands of the ngx extension (port of the Angular extension's commands.ts).
 */

import * as vscode from 'vscode';
import * as lsp from 'vscode-languageclient/node';

import {NgxLanguageClient} from './client';
import {ApplyCompletionCodeActionCommandId, GoToComponentCommandId} from './protocol';

type Command =
  | {id: string; isTextEditorCommand: false; execute(...args: any[]): Promise<unknown>}
  | {id: string; isTextEditorCommand: true; execute(textEditor: vscode.TextEditor): Promise<unknown>};

/** Restarts the language server (stops the process and spawns a new one). */
function restartServer(client: NgxLanguageClient): Command {
  return {
    id: 'ngx.restartServer',
    isTextEditorCommand: false,
    async execute() {
      await client.stop();
      await client.start();
    },
  };
}

/** Opens the server log file, offering to enable logging when it is off. */
function openLogFile(client: NgxLanguageClient): Command {
  return {
    id: 'ngx.openLogFile',
    isTextEditorCommand: false,
    async execute() {
      const logFile = client.initializeResult?.serverOptions?.logFile;
      if (!logFile) {
        const selection = await vscode.window.showErrorMessage(
          `ngx server logging is off. Please set 'ngx.log' and restart the server.`,
          'Enable logging and restart server',
        );
        if (selection) {
          // The server restarts because the configuration changed.
          await vscode.workspace.getConfiguration().update('ngx.log', 'verbose', false);
        }
        return;
      }
      const document = await vscode.workspace.openTextDocument(logFile);
      return vscode.window.showTextDocument(document);
    },
  };
}

/** Shows the language client's output channel. */
function showOutputChannel(client: NgxLanguageClient): Command {
  return {
    id: 'ngx.showOutputChannel',
    isTextEditorCommand: false,
    async execute() {
      client.outputChannel.show(true);
    },
  };
}

/** From an external template, goes to the component(s) using it as templateUrl. */
function goToComponentWithTemplateFile(client: NgxLanguageClient): Command {
  return {
    id: GoToComponentCommandId,
    isTextEditorCommand: true,
    async execute(textEditor: vscode.TextEditor) {
      const locations = await client.getComponentsForOpenExternalTemplate(textEditor);
      if (locations === undefined || locations.length === 0) {
        vscode.window.showInformationMessage('No component uses this file as its templateUrl.');
        return;
      }
      await vscode.commands.executeCommand(
        'editor.action.goToLocations',
        textEditor.document.uri,
        textEditor.selection.active,
        locations,
        'peek' /* when there are several results */,
      );
    },
  };
}

/** From a component, goes to its template (inline or external). */
function goToTemplateForComponent(client: NgxLanguageClient): Command {
  return {
    id: 'ngx.goToTemplateForComponent',
    isTextEditorCommand: true,
    async execute(textEditor: vscode.TextEditor) {
      const location = await client.getTemplateLocationForComponent(textEditor);
      if (location === null) {
        vscode.window.showInformationMessage('No component template found at the cursor.');
        return;
      }
      await vscode.commands.executeCommand(
        'editor.action.goToLocations',
        textEditor.document.uri,
        textEditor.selection.active,
        [location],
        'goto' /* there is a single result */,
      );
    },
  };
}

/** Applies the cross-file edits of an accepted completion (e.g. `imports:`). */
function applyCompletionCodeAction(client: NgxLanguageClient): Command {
  return {
    id: ApplyCompletionCodeActionCommandId,
    isTextEditorCommand: false,
    async execute(...edits: lsp.WorkspaceEdit[]) {
      await client.applyWorkspaceEdits(edits);
    },
  };
}

/** Registers all ngx commands. */
export function registerCommands(client: NgxLanguageClient, context: vscode.ExtensionContext): void {
  const commands: Command[] = [
    restartServer(client),
    openLogFile(client),
    showOutputChannel(client),
    goToComponentWithTemplateFile(client),
    goToTemplateForComponent(client),
    applyCompletionCodeAction(client),
  ];
  for (const command of commands) {
    const disposable = command.isTextEditorCommand
      ? vscode.commands.registerTextEditorCommand(command.id, command.execute)
      : vscode.commands.registerCommand(command.id, command.execute);
    context.subscriptions.push(disposable);
  }
}
