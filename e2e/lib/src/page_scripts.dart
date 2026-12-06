// JavaScript evaluated in the page by the harness.

/// Serializes the DOM under `body` into indented lines, normalized so that
/// ngx_next and Angular renderings of the same app compare equal:
///
/// * dropped: comments (both frameworks anchor views with comments, with
///   different contents), `script`/`style`/`link`/`template` elements, and
///   the framework attributes `_ngcontent-*`, `_nghost-*`, `ng-version`,
///   `ng-reflect-*`, `ng-server-context`, `ngh`, `ngskiphydration`,
///   `jsaction`, `ngb` and `ng-app-id`;
/// * attributes sorted; `class` sorted and deduplicated; `style` parsed into
///   sorted declarations;
/// * adjacent text nodes (also across dropped comments) merged, whitespace
///   collapsed and trimmed, whitespace-only text dropped;
/// * form control state added as pseudo attributes (`:value`, `:checked`,
///   `:selected`, `:disabled`), since it lives in properties;
/// * open shadow roots serialized as `#shadow-root` children.
const String domSnapshotScript = r'''
() => {
  const SKIP = new Set(['SCRIPT', 'STYLE', 'LINK', 'TEMPLATE', 'NOSCRIPT']);
  const DROP = new Set(['ng-version', 'ng-server-context', 'ngh', 'ngskiphydration', 'jsaction', 'ngb', 'ng-app-id']);
  const dropAttr = (n) => DROP.has(n) || n.startsWith('_ngcontent-') || n.startsWith('_nghost-') || n.startsWith('ng-reflect-');
  const norm = (s) => s.replace(/\s+/g, ' ').trim();
  const styleNorm = (s) => s.split(';').map((d) => d.trim()).filter((d) => d).map((d) => {
    const i = d.indexOf(':');
    return i < 0 ? d : d.slice(0, i).trim().toLowerCase() + ': ' + norm(d.slice(i + 1));
  }).sort().join('; ');
  const lines = [];
  const walk = (parent, depth) => {
    let text = null;
    const flush = () => {
      if (text !== null) {
        const t = norm(text);
        if (t) lines.push('  '.repeat(depth) + JSON.stringify(t));
        text = null;
      }
    };
    for (const n of parent.childNodes) {
      if (n.nodeType === 3) { text = (text ?? '') + n.data; continue; }
      if (n.nodeType !== 1) continue; // comments and others: merge the text around them
      if (SKIP.has(n.tagName)) continue;
      flush();
      const attrs = [];
      for (const a of n.attributes) {
        if (dropAttr(a.name)) continue;
        let v = a.value;
        if (a.name === 'class') v = [...new Set(v.split(/\s+/).filter((c) => c))].sort().join(' ');
        if (a.name === 'style') v = styleNorm(v);
        if ((a.name === 'class' || a.name === 'style') && !v) continue;
        attrs.push(a.name + '=' + JSON.stringify(v));
      }
      const tag = n.tagName.toLowerCase();
      if (tag === 'input' || tag === 'textarea' || tag === 'select') {
        if (n.type === 'checkbox' || n.type === 'radio') attrs.push(':checked=' + n.checked);
        else attrs.push(':value=' + JSON.stringify(n.value));
        if (n.disabled) attrs.push(':disabled');
      }
      if (tag === 'option' && n.selected) attrs.push(':selected');
      attrs.sort();
      lines.push('  '.repeat(depth) + '<' + tag + (attrs.length ? ' ' + attrs.join(' ') : '') + '>');
      if (n.shadowRoot) {
        lines.push('  '.repeat(depth + 1) + '#shadow-root');
        walk(n.shadowRoot, depth + 2);
      }
      walk(n, depth + 1);
    }
    flush();
  };
  walk(document.body, 0);
  return lines.join('\n');
}
''';

/// Resolves after two animation frames and a macrotask: lets the zoneless
/// schedulers of both frameworks (requestAnimationFrame / setTimeout races)
/// run change detection and render.
const String settleScript = r'''
() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(resolve, 0))))
''';

/// Resolves when no Web Animation (CSS transitions and animations included)
/// is running, so screenshots never catch an animation midway.
const String animationsDoneScript = r'''
async () => {
  for (let i = 0; i < 200; i++) {
    const running = document.getAnimations({subtree: true}).filter((a) => a.playState === 'running' || a.playState === 'pending');
    if (!running.length) return true;
    await Promise.all(running.map((a) => a.finished.catch(() => null)));
    await new Promise((r) => requestAnimationFrame(r));
  }
  return false;
}
''';

/// Init script of server-rendered pages: once the server HTML is parsed
/// (readyState `interactive`, before the deferred client script runs),
/// remembers every element and non-empty text node of `body`, to check
/// after hydration that they were reused rather than re-created.
const String hydrationProbeInitScript = r'''
(() => {
  window.__e2eHydration = {nodes: null};
  document.addEventListener('readystatechange', () => {
    if (document.readyState !== 'interactive' || window.__e2eHydration.nodes) return;
    const nodes = [];
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
    for (let n = walker.currentNode; n; n = walker.nextNode()) {
      if (n.nodeType === 3 && !n.data.trim()) continue;
      if (n.nodeType === 1 && (n.tagName === 'SCRIPT' || n.tagName === 'STYLE')) continue;
      nodes.push(n);
    }
    window.__e2eHydration.nodes = nodes;
    window.__e2eHydration.html = document.body.innerHTML;
  });
})();
''';

/// After hydration: the server nodes no longer in the document, and the
/// nodes of the document that the server did not render.
const String hydrationReportScript = r'''
() => {
  const h = window.__e2eHydration;
  if (!h || !h.nodes) return {error: 'no server nodes recorded'};
  const describe = (n) => n.nodeType === 3 ? JSON.stringify(n.data.trim().slice(0, 40))
      : '<' + n.tagName.toLowerCase() + (n.id ? '#' + n.id : '') + (n.className && typeof n.className === 'string' ? '.' + n.className.trim().split(/\s+/).join('.') : '') + '>';
  const server = new Set(h.nodes);
  const detached = h.nodes.filter((n) => !n.isConnected).map(describe);
  const added = [];
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
  for (let n = walker.currentNode; n; n = walker.nextNode()) {
    if (n.nodeType === 3 && !n.data.trim()) continue;
    if (n.nodeType === 1 && (n.tagName === 'SCRIPT' || n.tagName === 'STYLE')) continue;
    if (!server.has(n)) added.push(describe(n));
  }
  const leftovers = [...document.querySelectorAll('[ngh]')].length;
  return {server: h.nodes.length, detached, added, nghLeft: leftovers};
}
''';
