// Port of angular/packages/service-worker/worker/src/database.ts.

/// An abstract table, with the ability to read/write objects stored under
/// keys.
abstract class Table {
  /// The name of this table in the database.
  String get name;

  /// Deletes [key] from the table.
  Future<bool> delete(String key);

  /// All the keys currently stored in the table.
  Future<List<String>> keys();

  /// Reads the JSON value stored under [key]; throws [NotFound] if missing.
  Future<Object?> read(String key);

  /// Writes a JSON value for [key], overwriting any previous value.
  Future<void> write(String key, Object value);
}

/// An abstract database, consisting of multiple named [Table]s.
abstract class Database {
  /// Deletes an entire table, by name.
  Future<bool> delete(String table);

  /// All tables by name.
  Future<List<String>> list();

  /// Opens a table.
  Future<Table> open(String table, [Object? cacheQueryOptions]);
}

/// Thrown by [Table.read] if the given key is not found in the table.
class NotFound implements Exception {
  NotFound(this.table, this.key);
  final String table;
  final String key;

  @override
  String toString() => 'NotFound($table, $key)';
}
