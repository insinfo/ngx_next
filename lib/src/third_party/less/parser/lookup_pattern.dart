// Port of less.js `lib/less/parser/lookup-pattern.js`. Apache License 2.0, see LICENSE.

/// What goes between the brackets of a lookup: `[@key]`, `[$prop]`, `[key]`...
const String lookupKey = r'(?:[@$]{0,2})[_a-zA-Z0-9-]*';

/// Any number of them.
const String lookupChain = '(?:\\[$lookupKey\\])*';

/// The name of a variable (without `@`), with its lookups.
const String variableWithLookups = '[\\w-]+$lookupChain';
