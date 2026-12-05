/**
 * The ngx language client: starts `ngx language-server` and routes editor
 * requests to it. Port of the Angular extension's AngularLanguageClient.
 *
 * Requests for Dart files are only sent for positions inside ngx annotation
 * strings (templates, styles, host bindings); the rest of a Dart file is the
 * Dart analysis server's. Inline templates additionally get VS Code's own
 * HTML completions/hovers through a virtual HTML document, as in Angular.
 */

import * as vscode from 'vscode';
import * as lsp from 'vscode-languageclient/node';

import {
  isInsideStringLiteral,
  isNotDartOrSupportedAnnotationField,
  isNotDartOrSupportedAnnotationRange,
} from './embedded_support';
import {
  GetComponentsWithTemplateFile,
  GetTemplateLocationForComponent,
  IsInNgxProject,
  ProjectLoadingFinish,
  ProjectLoadingStart,
  ServerOptions,
} from './protocol';
import {resolveServerCommand} from './server_launcher';

const EMBEDDED_SCHEME = 'ngx-embedded-content';

function isDartDocument(document: vscode.TextDocument): boolean {
  return document.languageId === 'dart' || document.uri.path.endsWith('.dart');
}

export class NgxLanguageClient implements vscode.Disposable {
  private client: lsp.LanguageClient | null = null;
  private readonly disposables: vscode.Disposable[] = [];
  private readonly sessionDisposables: vscode.Disposable[] = [];
  readonly outputChannel: vscode.OutputChannel;
  private readonly clientOptions: lsp.LanguageClientOptions;
  private readonly name = 'ngx Language Service';
  private readonly virtualDocumentContents = new Map<string, string>();
  /** Whether each file (by URI) belongs to an ngx package. */
  private readonly fileToIsInNgxProject = new Map<string, boolean>();

  constructor(private readonly context: vscode.ExtensionContext) {
    this.outputChannel = vscode.window.createOutputChannel(this.name);

    this.disposables.push(
      vscode.workspace.registerTextDocumentContentProvider(EMBEDDED_SCHEME, {
        provideTextDocumentContent: (uri) => this.virtualDocumentContents.get(uri.toString()),
      }),
      vscode.workspace.onDidChangeConfiguration(() => this.fileToIsInNgxProject.clear()),
      vscode.workspace.onDidCloseTextDocument((document) => {
        this.fileToIsInNgxProject.delete(document.uri.toString());
      }),
    );

    this.clientOptions = {
      documentSelector: [
        {scheme: 'file', language: 'html'},
        {scheme: 'file', language: 'dart'},
      ],
      synchronize: {
        // The server registers its file watchers itself
        // (workspace/didChangeWatchedFiles dynamic registration).
        configurationSection: ['ngx'],
      },
      revealOutputChannelOn: lsp.RevealOutputChannelOn.Never,
      outputChannel: this.outputChannel,
      middleware: {
        provideCodeActions: async (document, range, context, token, next) => {
          if (
            (await this.isInNgxProject(document)) &&
            isNotDartOrSupportedAnnotationRange(document, range)
          ) {
            return next(document, range, context, token);
          }
          return undefined;
        },
        prepareRename: async (document, position, token, next) => {
          // Renames are only offered inside strings: elsewhere in a Dart file
          // the Dart extension owns renames, and VS Code would otherwise pick
          // one of the two providers unpredictably.
          if ((await this.isInNgxProject(document)) && isInsideStringLiteral(document, position)) {
            return next(document, position, token);
          }
          return undefined;
        },
        provideDefinition: async (document, position, token, next) => {
          if (await this.isServed(document, position)) {
            return next(document, position, token);
          }
          return undefined;
        },
        provideTypeDefinition: async (document, position, token, next) => {
          if (await this.isServed(document, position)) {
            return next(document, position, token);
          }
          return undefined;
        },
        provideReferences: async (document, position, options, token, next) => {
          if (await this.isServed(document, position)) {
            return next(document, position, options, token);
          }
          return undefined;
        },
        provideHover: async (document, position, token, next) => {
          if (!(await this.isServed(document, position))) {
            return undefined;
          }
          const ngxHover = next(document, position, token);
          if (!isDartDocument(document)) {
            return ngxHover;
          }
          // Inline template: fall back to VS Code's HTML hover.
          const htmlHovers = vscode.commands.executeCommand<vscode.Hover[]>(
            'vscode.executeHoverProvider',
            this.createVirtualHtmlDoc(document),
            position,
          );
          const [ngx, html] = await Promise.all([ngxHover, htmlHovers]);
          return ngx ?? html?.[0];
        },
        provideSignatureHelp: async (document, position, context, token, next) => {
          if (await this.isServed(document, position)) {
            return next(document, position, context, token);
          }
          return undefined;
        },
        provideCompletionItem: async (document, position, context, token, next) => {
          if (!(await this.isServed(document, position))) {
            return undefined;
          }
          const ngxCompletions = next(document, position, context, token);
          if (!isDartDocument(document)) {
            return ngxCompletions;
          }
          // Inline template: add VS Code's HTML completions (tags, entities).
          const htmlCompletions = vscode.commands.executeCommand<vscode.CompletionList>(
            'vscode.executeCompletionItemProvider',
            this.createVirtualHtmlDoc(document),
            position,
            context.triggerCharacter,
          );
          const [ngx, html] = await Promise.all([ngxCompletions, htmlCompletions]);
          const ngxItems = Array.isArray(ngx) ? ngx : (ngx?.items ?? []);
          return [...ngxItems, ...(html?.items ?? [])];
        },
        provideLinkedEditingRange: async (document, position, token, next) => {
          if (await this.isServed(document, position)) {
            return next(document, position, token);
          }
          return undefined;
        },
        provideDocumentSymbols: async (document, token, next) => {
          if (await this.isInNgxProject(document)) {
            return next(document, token);
          }
          return undefined;
        },
        provideFoldingRanges: async (document, context, token, next) => {
          if (await this.isInNgxProject(document)) {
            return next(document, context, token);
          }
          return null;
        },
        provideInlayHints: async (document, range, token, next) => {
          if (!(await this.isInNgxProject(document))) {
            return null;
          }
          const text = document.getText();
          if (isDartDocument(document) && !text.includes('@Component') && !text.includes('@Directive')) {
            return null;
          }
          return next(document, range, token);
        },
        provideDocumentSemanticTokens: async (document, token, next) => {
          // VS Code does not merge semantic tokens from several providers: for
          // Dart files ours would replace the Dart extension's tokens for the
          // whole file. Inline templates keep their TextMate highlighting.
          // TODO(ngx): merge with the Dart analysis server's tokens.
          if (isDartDocument(document) || !(await this.isInNgxProject(document))) {
            return null;
          }
          return next(document, token);
        },
        provideCodeLenses: async (document, token, next) => {
          if (!isDartDocument(document) && (await this.isInNgxProject(document))) {
            return next(document, token);
          }
          return null;
        },
      },
    };
  }

  /** Whether requests at [position] of [document] go to the ngx server. */
  private async isServed(document: vscode.TextDocument, position: vscode.Position): Promise<boolean> {
    return (
      (await this.isInNgxProject(document)) && isNotDartOrSupportedAnnotationField(document, position)
    );
  }

  async applyWorkspaceEdits(workspaceEdits: lsp.WorkspaceEdit[]): Promise<void> {
    for (const edit of workspaceEdits) {
      const workspaceEdit = await this.client?.protocol2CodeConverter.asWorkspaceEdit(edit);
      if (workspaceEdit === undefined) {
        continue;
      }
      await vscode.workspace.applyEdit(workspaceEdit);
    }
  }

  private async isInNgxProject(document: vscode.TextDocument): Promise<boolean> {
    if (this.client === null) {
      return false;
    }
    const uri = document.uri.toString();
    const cached = this.fileToIsInNgxProject.get(uri);
    if (cached !== undefined) {
      return cached;
    }
    try {
      const response = await this.client.sendRequest(IsInNgxProject, {
        textDocument: this.client.code2ProtocolConverter.asTextDocumentIdentifier(document),
      });
      if (response == null) {
        // Unknown for now: answer false without caching.
        return false;
      }
      this.fileToIsInNgxProject.set(uri, response);
      return response;
    } catch {
      return false;
    }
  }

  private createVirtualHtmlDoc(document: vscode.TextDocument): vscode.Uri {
    const originalUri = document.uri.toString();
    const vdocUri = vscode.Uri.file(encodeURIComponent(originalUri) + '.html').with({
      scheme: EMBEDDED_SCHEME,
      authority: 'html',
    });
    this.virtualDocumentContents.set(vdocUri.toString(), document.getText());
    return vdocUri;
  }

  /** Spawns the server and connects to it. */
  async start(): Promise<void> {
    if (this.client !== null) {
      throw new Error('An existing client is running. Call stop() first.');
    }
    const config = vscode.workspace.getConfiguration();
    const server = await resolveServerCommand(config, this.constructArgs(config));
    if (server === undefined) {
      this.outputChannel.appendLine(
        'No workspace package depends on ngx_next; set "ngx.server.path" to run the language server anyway.',
      );
      return;
    }
    this.outputChannel.appendLine(`Starting ngx language server: ${server.description}`);
    const executable: lsp.Executable = {
      command: server.command,
      args: server.args,
      options: {cwd: server.cwd},
    };
    const serverOptions: lsp.ServerOptions = {run: executable, debug: executable};

    // 'ngx' is the configuration prefix of `ngx.trace.server`.
    this.client = new lsp.LanguageClient('ngx', this.name, serverOptions, this.clientOptions);
    await this.client.start();
    this.sessionDisposables.push(
      registerNotificationHandlers(this.client, () => this.fileToIsInNgxProject.clear()),
    );
  }

  private constructArgs(config: vscode.WorkspaceConfiguration): string[] {
    const args: string[] = [];
    const log = config.get<string>('ngx.log', 'off');
    if (log !== 'off') {
      // The server creates the file.
      const logFile = vscode.Uri.joinPath(this.context.logUri, 'ngx-language-server.log').fsPath;
      args.push('--logFile', logFile, '--logVerbosity', log);
    }
    const suppress = config.get<string>('ngx.suppressDiagnosticCodes', '').trim();
    if (suppress) {
      args.push('--suppressDiagnosticCodes', suppress);
    }
    const delay = config.get<number>('ngx.diagnostics.delay', 300);
    if (Number.isFinite(delay) && delay >= 0) {
      args.push('--diagnosticsDelay', String(Math.round(delay)));
    }
    if (!config.get<boolean>('ngx.suggest.includeCompletionsWithSnippetText', true)) {
      args.push('--noSnippetCompletions');
    }
    if (!config.get<boolean>('ngx.server.useClientSideFileWatcher', true)) {
      args.push('--useServerSideFileWatcher');
    }
    args.push(...config.get<string[]>('ngx.server.extraArgs', []));
    return args;
  }

  async stop(): Promise<void> {
    if (this.client === null) {
      return;
    }
    await this.client.stop();
    this.outputChannel.clear();
    this.disposeSessionDisposables();
    this.client = null;
    this.fileToIsInNgxProject.clear();
    this.virtualDocumentContents.clear();
  }

  get initializeResult(): (lsp.InitializeResult & {serverOptions?: ServerOptions}) | undefined {
    return this.client?.initializeResult as (lsp.InitializeResult & {serverOptions?: ServerOptions}) | undefined;
  }

  async getComponentsForOpenExternalTemplate(
    textEditor: vscode.TextEditor,
  ): Promise<vscode.Location[] | undefined> {
    if (this.client === null) {
      return undefined;
    }
    const response = await this.client.sendRequest(GetComponentsWithTemplateFile, {
      textDocument: this.client.code2ProtocolConverter.asTextDocumentIdentifier(textEditor.document),
    });
    if (response == null) {
      return undefined;
    }
    const p2c = this.client.protocol2CodeConverter;
    return response.map((l) => new vscode.Location(p2c.asUri(l.uri), p2c.asRange(l.range)));
  }

  async getTemplateLocationForComponent(textEditor: vscode.TextEditor): Promise<vscode.Location | null> {
    if (this.client === null) {
      return null;
    }
    const c2p = this.client.code2ProtocolConverter;
    const response = await this.client.sendRequest(GetTemplateLocationForComponent, {
      textDocument: c2p.asTextDocumentIdentifier(textEditor.document),
      position: c2p.asPosition(textEditor.selection.active),
    });
    if (response == null) {
      return null;
    }
    const p2c = this.client.protocol2CodeConverter;
    return new vscode.Location(p2c.asUri(response.uri), p2c.asRange(response.range));
  }

  private disposeSessionDisposables(): void {
    for (let d = this.sessionDisposables.pop(); d !== undefined; d = this.sessionDisposables.pop()) {
      d.dispose();
    }
  }

  dispose(): void {
    this.disposeSessionDisposables();
    for (let d = this.disposables.pop(); d !== undefined; d = this.disposables.pop()) {
      d.dispose();
    }
  }
}

function registerNotificationHandlers(
  client: lsp.LanguageClient,
  onProjectStateChange: () => void,
): vscode.Disposable {
  let finishLoading: (() => void) | undefined;
  return vscode.Disposable.from(
    client.onNotification(ProjectLoadingStart, () => {
      onProjectStateChange();
      if (finishLoading) return;
      void vscode.window.withProgress(
        {location: vscode.ProgressLocation.Window, title: 'Initializing ngx language features'},
        () =>
          new Promise<void>((resolve) => {
            finishLoading = resolve;
          }),
      );
    }),
    client.onNotification(ProjectLoadingFinish, () => {
      onProjectStateChange();
      finishLoading?.();
      finishLoading = undefined;
    }),
  );
}
