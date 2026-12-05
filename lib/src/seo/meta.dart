// Port of angular/packages/platform-browser/src/browser/meta.ts and title.ts,
// plus ngx_next SEO helpers (canonical URL, robots, Open Graph / Twitter
// cards, hreflang alternates and JSON-LD structured data) that work
// identically during SSR and in the browser.
import 'dart:convert';

import '../core/render/dom_adapter.dart';
import '../core/render/renderer.dart';

/// Attributes of a `<meta>` tag. Keys are attribute names, except
/// `httpEquiv` which maps to `http-equiv` (as in Angular).
typedef MetaDefinition = Map<String, String>;

const Map<String, String> _metaKeysMap = {'httpEquiv': 'http-equiv'};

String _metaKey(String prop) => _metaKeysMap[prop] ?? prop;

/// Manages the document title (Angular's `Title`).
class Title {
  Title(this._dom);
  final DomAdapter _dom;
  String getTitle() => _dom.getTitle();
  void setTitle(String newTitle) => _dom.setTitle(newTitle);
}

/// Manages `<meta>` tags (Angular's `Meta`).
class Meta {
  Meta(this._dom, this._renderer);
  final DomAdapter _dom;
  final Renderer _renderer;

  Object? addTag(MetaDefinition? tag, {bool forceCreation = false}) {
    if (tag == null) return null;
    return _getOrCreateElement(tag, forceCreation);
  }

  List<Object> addTags(List<MetaDefinition?> tags, {bool forceCreation = false}) => [
        for (final tag in tags)
          if (tag != null) _getOrCreateElement(tag, forceCreation),
      ];

  Object? getTag(String attrSelector) {
    if (attrSelector.isEmpty) return null;
    final meta = _dom.querySelector(_dom.document, _buildMetaSelector(attrSelector));
    return meta != null && _isMetaTag(meta) ? meta : null;
  }

  List<Object> getTags(String attrSelector) {
    if (attrSelector.isEmpty) return const [];
    return _dom
        .querySelectorAll(_dom.document, _buildMetaSelector(attrSelector))
        .where(_isMetaTag)
        .toList();
  }

  Object? updateTag(MetaDefinition tag, [String? selector]) {
    _validateMetaDefinition(tag);
    selector ??= _parseSelector(tag);
    final meta = getTag(selector);
    if (meta != null) {
      _setMetaElementAttributes(tag, meta);
      return meta;
    }
    return _getOrCreateElement(tag, true);
  }

  void removeTag(String attrSelector) {
    final t = getTag(attrSelector);
    if (t != null) removeTagElement(t);
  }

  void removeTagElement(Object meta) => _dom.remove(meta);

  Object _getOrCreateElement(MetaDefinition meta, bool forceCreation) {
    _validateMetaDefinition(meta);
    if (!forceCreation) {
      final selector = _parseSelector(meta);
      for (final elem in getTags(selector)) {
        if (_containsAttributes(meta, elem)) return elem;
      }
    }
    final element = _renderer.createElement('meta');
    _setMetaElementAttributes(meta, element);
    _renderer.appendChild(_dom.head, element);
    return element;
  }

  void _setMetaElementAttributes(MetaDefinition tag, Object el) {
    tag.forEach((prop, value) => _renderer.setAttribute(el, _metaKey(prop), value));
  }

  bool _containsAttributes(MetaDefinition tag, Object elem) =>
      tag.entries.every((e) => _dom.getAttribute(elem, _metaKey(e.key)) == e.value);

  bool _isMetaTag(Object tag) => _dom.nodeName(tag).toLowerCase() == 'meta';
}

String _buildMetaSelector(String attrSelector) => 'meta[$attrSelector]';

void _validateMetaDefinition(MetaDefinition tag) {
  for (final prop in tag.keys) {
    final attributeName = _metaKey(prop);
    if (attributeName.toLowerCase().startsWith('on')) {
      throw StateError("NG05105: The Meta service does not allow setting event handler attribute "
          "'$attributeName' for security reasons.");
    }
  }
}

String _parseSelector(MetaDefinition tag) {
  final attr = tag.containsKey('name') ? 'name' : 'property';
  return '$attr=${_escapeSelectorValue(tag[attr] ?? '')}';
}

String _escapeSelectorValue(String value) => '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// High-level SEO helper (ngx_next addition). Every method is idempotent so
/// it can be called on each navigation, on the server and in the browser.
class Seo {
  Seo(this._dom, this._renderer, this.title, this.meta);

  final DomAdapter _dom;
  final Renderer _renderer;
  final Title title;
  final Meta meta;

  /// Sets title, description and the matching Open Graph / Twitter tags.
  void setPage({
    String? pageTitle,
    String? description,
    String? canonicalUrl,
    String? image,
    String? type,
    String? siteName,
    String? locale,
    String twitterCard = 'summary_large_image',
    String? robots,
  }) {
    if (pageTitle != null) {
      title.setTitle(pageTitle);
      meta.updateTag({'property': 'og:title', 'content': pageTitle});
      meta.updateTag({'name': 'twitter:title', 'content': pageTitle});
    }
    if (description != null) {
      meta.updateTag({'name': 'description', 'content': description});
      meta.updateTag({'property': 'og:description', 'content': description});
      meta.updateTag({'name': 'twitter:description', 'content': description});
    }
    if (canonicalUrl != null) {
      setCanonical(canonicalUrl);
      meta.updateTag({'property': 'og:url', 'content': canonicalUrl});
    }
    if (image != null) {
      meta.updateTag({'property': 'og:image', 'content': image});
      meta.updateTag({'name': 'twitter:image', 'content': image});
    }
    if (type != null) meta.updateTag({'property': 'og:type', 'content': type});
    if (siteName != null) meta.updateTag({'property': 'og:site_name', 'content': siteName});
    if (locale != null) meta.updateTag({'property': 'og:locale', 'content': locale});
    meta.updateTag({'name': 'twitter:card', 'content': twitterCard});
    if (robots != null) setRobots(robots);
  }

  /// `<meta name="robots" content="index,follow">`
  void setRobots(String content) => meta.updateTag({'name': 'robots', 'content': content});

  /// `<link rel="canonical" href="...">`
  void setCanonical(String href) => _upsertLink('link[rel="canonical"]', {'rel': 'canonical', 'href': href});

  /// `<link rel="alternate" hreflang="..." href="...">` for each locale.
  void setAlternateLanguages(Map<String, String> hrefByLang) {
    for (final old in _dom.querySelectorAll(_dom.head, 'link[rel="alternate"][hreflang]')) {
      _dom.remove(old);
    }
    hrefByLang.forEach((lang, href) {
      final link = _renderer.createElement('link');
      _renderer
        ..setAttribute(link, 'rel', 'alternate')
        ..setAttribute(link, 'hreflang', lang)
        ..setAttribute(link, 'href', href)
        ..appendChild(_dom.head, link);
    });
  }

  /// Adds or replaces a JSON-LD block identified by [id]
  /// (`<script type="application/ld+json" id="...">`).
  void setJsonLd(String id, Object? data) {
    final existing = _dom.getElementById(id);
    if (existing != null) _dom.remove(existing);
    final script = _renderer.createElement('script');
    _renderer
      ..setAttribute(script, 'type', 'application/ld+json')
      ..setAttribute(script, 'id', id)
      ..appendChild(script, _renderer.createText(jsonEncode(data).replaceAll('<', r'\u003C')))
      ..appendChild(_dom.head, script);
  }

  void removeJsonLd(String id) {
    final existing = _dom.getElementById(id);
    if (existing != null) _dom.remove(existing);
  }

  void _upsertLink(String selector, Map<String, String> attrs) {
    var link = _dom.querySelector(_dom.head, selector);
    if (link == null) {
      link = _renderer.createElement('link');
      _renderer.appendChild(_dom.head, link);
    }
    attrs.forEach((k, v) => _renderer.setAttribute(link!, k, v));
  }
}
