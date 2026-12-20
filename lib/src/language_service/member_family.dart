// The declarations a member shares its name with, and the Dart code naming it
// outside of their classes.
//
// TypeScript's `findReferences` and `findRenameLocations` (which Angular's
// language service uses) follow a member through the class hierarchy and
// through every expression of the program. The scanner-based model has no
// types for the bodies of Dart code: it follows the hierarchy and the static
// accesses, and reports the other places where the name may be the member's.
import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/ngx/program.dart';
import 'project.dart';
import 'types.dart';

/// The classes a member is declared in or inherited by.
class MemberFamily {
  MemberFamily._(this.name, this.declaring, this.inheriting);
  final String name;

  /// The classes declaring the member: overrides and overridden ones.
  final List<ClassElement> declaring;

  /// The classes of the project that inherit it without declaring it.
  final List<ClassElement> inheriting;

  late final Set<DartClassInfo> _declaring = Set.identity()..addAll(declaring.map((c) => c.info));

  bool declares(ClassElement c) => _declaring.contains(c.info);
}

bool _declares(DartClassInfo c, String name) =>
    c.fields.any((f) => f.name == name && !f.isStatic) || c.methods.any((m) => m.name == name && !m.isStatic);

LibraryNode _root(LibraryNode lib) => lib.partOwner ?? lib;

/// The classes of the project, each with its supertypes (itself first).
List<(ClassElement, List<ClassElement>)> _hierarchy(LsProject project) => project.cached('classHierarchy', () {
      final ts = project.types;
      final out = <(ClassElement, List<ClassElement>)>[];
      for (final f in project.sourceFiles) {
        final lib = project.libraryForPath(f);
        if (lib == null) continue;
        for (final c in lib.info.classes) {
          final element = ts.classElement(lib, c);
          final type = InterfaceType(element, [for (final _ in element.typeParameters) dynamicType]);
          out.add((element, [for (final s in ts.allSupertypes(type)) s.element]));
        }
      }
      return out;
    });

/// The family of [member] in the class hierarchies of the project.
MemberFamily memberFamily(LsProject project, MemberElement member) {
  final name = member.name;
  if (member.isStatic) return MemberFamily._(name, [member.owner], const []);
  // The private members of another library are others.
  final library = name.startsWith('_') ? _root(member.library).uri : null;
  bool related(ClassElement c) => library == null || _root(c.library).uri == library;

  final declaring = <ClassElement>[member.owner];
  final found = Set<DartClassInfo>.identity()..add(member.owner.info);
  final hierarchy = _hierarchy(project);
  for (var count = 0; count != found.length;) {
    count = found.length;
    for (final (_, supertypes) in hierarchy) {
      if (!supertypes.any((s) => found.contains(s.info))) continue;
      for (final s in supertypes) {
        if (related(s) && _declares(s.info, name) && found.add(s.info)) declaring.add(s);
      }
    }
  }
  return MemberFamily._(name, declaring, [
    for (final (c, supertypes) in hierarchy)
      if (related(c) && !found.contains(c.info) && supertypes.any((s) => found.contains(s.info))) c,
  ]);
}

/// Whether [name], written alone in a class of [lib] that inherits a member
/// of that name, is a declaration of the library or of its imports instead.
bool isTopLevelName(LsProject project, LibraryNode lib, String name) {
  try {
    return project.program.resolve(lib, name) != null;
  } on ProgramError {
    return true;
  }
}

/// The places of the project's Dart code where [name] is read from some
/// object (`x.name`), each with whether it is a static access to
/// [member]'s class. The ones of `this` and `super` are not listed: they
/// belong to their classes.
Iterable<(LibraryNode, int, {bool isStatic})> memberAccesses(LsProject project, MemberElement member) sync* {
  final name = member.name;
  final pattern = RegExp('(?:([\\w\$]+)\\s*)?(?:\\?|\\.)?\\.\\s*(${RegExp.escape(name)})(?![\\w\$])');
  final owner = _root(member.library);
  final reaching = _librariesSeeing(project, owner.uri);
  for (final f in project.sourceFiles) {
    final text = project.readText(f);
    if (text == null || !text.contains(name)) continue;
    final lib = project.libraryForPath(f);
    if (lib == null || !reaching.contains(_root(lib).uri)) continue;
    for (final m in pattern.allMatches(text)) {
      final receiver = m[1];
      if (receiver == 'this' || receiver == 'super') continue;
      final lineStart = text.lastIndexOf('\n', m.start) + 1;
      if (text.substring(lineStart, m.start).trimLeft().startsWith('//')) continue;
      final at = m.end - name.length;
      if (receiver != null) {
        Declaration? declaration;
        try {
          declaration = project.program.resolve(lib, receiver);
        } on ProgramError {
          // Imported from two libraries.
        }
        final type = declaration?.classInfo;
        if (type != null) {
          // A static access: to the member's class or to another one.
          if (member.isStatic && identical(type, member.owner.info)) yield (lib, at, isStatic: true);
          continue;
        }
        if (lib.info.directives.any((d) => d.prefix == receiver)) continue;
      }
      if (!member.isStatic) yield (lib, at, isStatic: false);
    }
  }
}

/// The libraries of the project that import [uri], directly or not, and
/// itself: only their code can hold its instances.
Set<Uri> _librariesSeeing(LsProject project, Uri uri) {
  final importers = project.cached('importers', () {
    final out = <Uri, Set<Uri>>{};
    final visited = <Uri>{};
    final queue = <LibraryNode>[
      for (final f in project.sourceFiles)
        if (project.libraryForPath(f) case final lib?) _root(lib),
    ];
    while (queue.isNotEmpty) {
      final lib = queue.removeLast();
      if (!visited.add(lib.uri)) continue;
      for (final target in project.program.directDependencies(lib)) {
        (out[target] ??= {}).add(lib.uri);
        // The libraries of the project reach each other through packages only
        // when those import the project back.
        if (visited.contains(target) || target.scheme == 'dart') continue;
        final node = project.program.load(target);
        if (node != null && node.uri == target) queue.add(_root(node));
      }
    }
    return out;
  });
  final out = <Uri>{uri};
  final queue = [uri];
  while (queue.isNotEmpty) {
    for (final i in importers[queue.removeLast()] ?? const <Uri>{}) {
      if (out.add(i)) queue.add(i);
    }
  }
  return out;
}
