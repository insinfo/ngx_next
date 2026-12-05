/**
 * Custom requests and notifications of the ngx language server
 * (lib/src/language_server/handlers/template_info.dart). They mirror the
 * `angular/...` messages of the Angular language server.
 */

import * as lsp from 'vscode-languageclient/node';

export interface GetComponentsWithTemplateFileParams {
  textDocument: lsp.TextDocumentIdentifier;
}

/** Components whose `templateUrl` is the given template. */
export const GetComponentsWithTemplateFile = new lsp.RequestType<
  GetComponentsWithTemplateFileParams,
  lsp.Location[] | null,
  void
>('ngx/getComponentsWithTemplateFile');

export interface GetTemplateLocationForComponentParams {
  textDocument: lsp.TextDocumentIdentifier;
  position: lsp.Position;
}

/** The template (inline or external) of the component at the position. */
export const GetTemplateLocationForComponent = new lsp.RequestType<
  GetTemplateLocationForComponentParams,
  lsp.Location | null,
  void
>('ngx/getTemplateLocationForComponent');

export interface IsInNgxProjectParams {
  textDocument: lsp.TextDocumentIdentifier;
}

/** Whether the document belongs to a package that uses ngx_next (null: unknown yet). */
export const IsInNgxProject = new lsp.RequestType<IsInNgxProjectParams, boolean | null, void>(
  'ngx/isInNgxProject',
);

export const ProjectLoadingStart = new lsp.NotificationType0('ngx/projectLoadingStart');
export const ProjectLoadingFinish = new lsp.NotificationType0('ngx/projectLoadingFinish');

/** Extra `initialize` result field (as in the Angular server). */
export interface ServerOptions {
  logFile?: string | null;
}

/** Command run by the "Go to component" code lens on external templates. */
export const GoToComponentCommandId = 'ngx.goToComponentWithTemplateFile';

/** Command applying the edits of a completion that touch other files. */
export const ApplyCompletionCodeActionCommandId = 'ngx.applyCompletionCodeAction';
