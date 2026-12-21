// Ports of the Angular CLI's `addEventDispatchContract` and
// `addNgcmAttribute`
// (angular-cli/packages/angular/build/src/utils/index-file/add-event-dispatch-contract.ts,
// ngcm-attribute.ts, @angular/build 22.3.0): the page of the server rendering
// gets the event dispatch contract (for the replay of the events that happen
// before hydration), and the client page the `ngcm` attribute (client render
// mode: hydration does not warn that the page was not rendered on the
// server).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import '../../core/hydration/interfaces.dart' show clientRenderModeFlag;
import '../../core/primitives/event_dispatch/contract_binary.dart'
    show eventDispatchContractScript, eventDispatchScriptId;
import 'html_rewriting_stream.dart';

/// [html] with the event dispatch contract script at the start of `<body>`.
String addEventDispatchContract(String html) {
  const script = '<script type="text/javascript" id="$eventDispatchScriptId">$eventDispatchContractScript</script>';
  late final RewritingStream rewriter;
  rewriter = RewritingStream(onStartTag: (tag, raw) {
    rewriter.emitStartTag(tag);
    if (tag.tagName == 'body') rewriter.emitRaw(script);
  });
  return rewriter.transform(html);
}

/// [html] with the `ngcm` attribute on `<body>`.
String addNgcmAttribute(String html) {
  late final RewritingStream rewriter;
  rewriter = RewritingStream(onStartTag: (tag, raw) {
    if (tag.tagName == 'body' && !tag.attrs.any((a) => a.name == clientRenderModeFlag)) {
      tag.attrs.add(HtmlAttribute(clientRenderModeFlag, ''));
    }
    rewriter.emitStartTag(tag);
  });
  return rewriter.transform(html);
}
