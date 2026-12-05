// Custom requests (the ngx/... counterparts of Angular's angular/... ones) and
// the "Go to component" code lens on external templates.
import '../json_rpc.dart';
import '../protocol.dart';
import '../uri.dart';
import 'utils.dart';

/// Request methods, shared with the VS Code client (editors/vscode).
abstract final class NgxRequests {
  static const getComponentsWithTemplateFile = 'ngx/getComponentsWithTemplateFile';
  static const getTemplateLocationForComponent = 'ngx/getTemplateLocationForComponent';
  static const isInNgxProject = 'ngx/isInNgxProject';
}

/// Notifications sent to the client.
abstract final class NgxNotifications {
  static const projectLoadingStart = 'ngx/projectLoadingStart';
  static const projectLoadingFinish = 'ngx/projectLoadingFinish';
}

/// Client command run by the code lens (see editors/vscode/src/commands.ts).
const goToComponentCommand = 'ngx.goToComponentWithTemplateFile';

/// `ngx/getComponentsWithTemplateFile`: the components whose `templateUrl`
/// is the given template.
Object? onGetComponentsWithTemplateFile(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  return [for (final l in doc.service.getComponentLocationsForTemplate(doc.path)) ctx.locationToJson(l)];
}

/// `ngx/getTemplateLocationForComponent`: the template of the component at
/// the position.
Object? onGetTemplateLocationForComponent(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final location = doc.service.getTemplateLocationForComponent(doc.path, position);
  return location == null ? null : ctx.locationToJson(location);
}

/// `ngx/isInNgxProject`: whether the document belongs to a package that uses
/// ngx_next (the client skips requests for other files). Null when unknown.
Object? onIsInNgxProject(HandlerContext ctx, Object? params) {
  final path = uriToPath(textDocumentUri(params));
  if (path == null) return false;
  return ctx.projects.projectFor(path) != null;
}

Object? onCodeLens(HandlerContext ctx, Object? params) {
  final uri = textDocumentUri(params);
  if (!uri.endsWith('.html')) return null;
  final doc = getDocumentContext(ctx, uri);
  if (doc == null || !doc.service.isAngularFile(doc.path)) return null;
  const top = {'line': 0, 'character': 0};
  return [
    {
      'range': {'start': top, 'end': top},
      'data': {'uri': uri},
    },
  ];
}

Object? onCodeLensResolve(HandlerContext ctx, Object? params) {
  final lens = asMap(params, 'code lens');
  final uri = asString(asMapOrNull(lens['data'])?['uri'], 'code lens data');
  final components = onGetComponentsWithTemplateFile(ctx, {
    'textDocument': {'uri': uri},
  });
  if (components is! List<Object?> || components.isEmpty) {
    // A lens without a command renders as a broken link in VS Code; failing
    // the resolve shows "no commands" instead (allowed by the spec).
    throw ResponseError(ErrorCodes.requestFailed, 'Could not determine component for $uri');
  }
  return {
    ...lens,
    'command': {
      'command': goToComponentCommand,
      'title': components.length > 1 ? 'Used as templateUrl in ${components.length} components' : 'Go to component',
    },
  };
}
