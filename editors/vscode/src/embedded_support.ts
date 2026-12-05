/**
 * Decides, without a round trip to the server, whether a position in a Dart
 * file can be served by the ngx language server: only template, style and
 * host strings of `@Component`/`@Directive` annotations (and strings of
 * `@HostBinding`/`@HostListener`) are. Everything else in a Dart file belongs
 * to the Dart analysis server.
 *
 * Port of the Angular client's embedded_support.ts, with a small Dart scanner
 * in place of the TypeScript scanner: raw and triple-quoted strings, string
 * interpolation (`${...}` may contain strings and braces), and nested block
 * comments.
 *
 * False positives are fine (the server answers with nothing); this only
 * avoids sending requests that cannot produce results.
 */

import * as vscode from 'vscode';

const NGX_ANNOTATION_ARGUMENTS = new Set([
  'template',
  'templateUrl',
  'styles',
  'styleUrls',
  'styleUrl',
  'host',
]);

const NGX_HOST_BINDING_ANNOTATIONS = new Set(['HostBinding', 'HostListener']);

export const enum TokenKind {
  Identifier,
  String,
  At,
  OpenParen,
  CloseParen,
  OpenBracket,
  CloseBracket,
  OpenBrace,
  CloseBrace,
  Colon,
  Comma,
  Semicolon,
  Other,
  EndOfFile,
}

export interface Token {
  kind: TokenKind;
  /** Offset of the first character. */
  start: number;
  /** Offset after the last character. */
  end: number;
}

function isIdentifierStart(c: string): boolean {
  return /[A-Za-z_$]/.test(c);
}

function isIdentifierPart(c: string): boolean {
  return /[A-Za-z0-9_$]/.test(c);
}

/** A forward-only scanner over Dart source text. */
export class DartScanner {
  private pos = 0;

  constructor(private readonly text: string) {}

  scan(): Token {
    this.skipTrivia();
    const text = this.text;
    const start = this.pos;
    if (start >= text.length) {
      return {kind: TokenKind.EndOfFile, start, end: start};
    }
    const c = text[start];
    // Raw strings: r'...', r"...", r'''...''', r"""...""".
    if ((c === 'r' || c === 'R') && (text[start + 1] === "'" || text[start + 1] === '"')) {
      this.pos = this.skipString(start + 1, /* raw */ true);
      return {kind: TokenKind.String, start, end: this.pos};
    }
    if (c === "'" || c === '"') {
      this.pos = this.skipString(start, /* raw */ false);
      return {kind: TokenKind.String, start, end: this.pos};
    }
    if (isIdentifierStart(c)) {
      let end = start + 1;
      while (end < text.length && isIdentifierPart(text[end])) end++;
      this.pos = end;
      return {kind: TokenKind.Identifier, start, end};
    }
    this.pos = start + 1;
    const single: {[c: string]: TokenKind} = {
      '@': TokenKind.At,
      '(': TokenKind.OpenParen,
      ')': TokenKind.CloseParen,
      '[': TokenKind.OpenBracket,
      ']': TokenKind.CloseBracket,
      '{': TokenKind.OpenBrace,
      '}': TokenKind.CloseBrace,
      ':': TokenKind.Colon,
      ',': TokenKind.Comma,
      ';': TokenKind.Semicolon,
    };
    return {kind: single[c] ?? TokenKind.Other, start, end: this.pos};
  }

  private skipTrivia(): void {
    const text = this.text;
    while (this.pos < text.length) {
      const c = text[this.pos];
      if (c === ' ' || c === '\t' || c === '\n' || c === '\r') {
        this.pos++;
      } else if (c === '/' && text[this.pos + 1] === '/') {
        const nl = text.indexOf('\n', this.pos);
        this.pos = nl < 0 ? text.length : nl + 1;
      } else if (c === '/' && text[this.pos + 1] === '*') {
        this.pos = this.skipBlockComment(this.pos);
      } else {
        return;
      }
    }
  }

  /** Dart block comments nest. Returns the offset after the comment. */
  private skipBlockComment(start: number): number {
    const text = this.text;
    let depth = 0;
    let i = start;
    while (i < text.length) {
      if (text[i] === '/' && text[i + 1] === '*') {
        depth++;
        i += 2;
      } else if (text[i] === '*' && text[i + 1] === '/') {
        depth--;
        i += 2;
        if (depth === 0) return i;
      } else {
        i++;
      }
    }
    return text.length;
  }

  /**
   * Skips the string literal whose opening quote is at [quoteStart]. Returns
   * the offset after the closing quote (or where an unterminated string ends).
   */
  private skipString(quoteStart: number, raw: boolean): number {
    const text = this.text;
    const q = text[quoteStart];
    const triple = text[quoteStart + 1] === q && text[quoteStart + 2] === q;
    const delimiter = triple ? q + q + q : q;
    let i = quoteStart + delimiter.length;
    while (i < text.length) {
      const c = text[i];
      if (text.startsWith(delimiter, i)) return i + delimiter.length;
      if (!triple && (c === '\n' || c === '\r')) return i; // unterminated
      if (!raw && c === '\\') {
        i += 2;
      } else if (!raw && c === '$' && text[i + 1] === '{') {
        i = this.skipInterpolation(i + 2);
      } else {
        i++;
      }
    }
    return text.length;
  }

  /** Skips Dart code up to the `}` closing an interpolation. */
  private skipInterpolation(start: number): number {
    const text = this.text;
    let depth = 1;
    let i = start;
    while (i < text.length) {
      const c = text[i];
      if (c === '{') {
        depth++;
        i++;
      } else if (c === '}') {
        depth--;
        i++;
        if (depth === 0) return i;
      } else if (c === "'" || c === '"') {
        i = this.skipString(i, false);
      } else if ((c === 'r' || c === 'R') && (text[i + 1] === "'" || text[i + 1] === '"')) {
        i = this.skipString(i + 1, true);
      } else if (c === '/' && text[i + 1] === '*') {
        i = this.skipBlockComment(i);
      } else if (c === '/' && text[i + 1] === '/') {
        const nl = text.indexOf('\n', i);
        i = nl < 0 ? text.length : nl + 1;
      } else {
        i++;
      }
    }
    return text.length;
  }
}

function isCursorInToken(token: Token, offset: number): boolean {
  return token.start <= offset && offset <= token.end;
}

/**
 * Whether [offset] is inside a string that is the value of one of
 * [argumentNames] (a named annotation argument such as `template:`), or a
 * string argument of one of [annotationNames] (such as `@HostListener(...)`).
 */
export function isInsideNgxStringLiteral(
  text: string,
  offset: number,
  argumentNames: ReadonlySet<string> = NGX_ANNOTATION_ARGUMENTS,
  annotationNames: ReadonlySet<string> = NGX_HOST_BINDING_ANNOTATIONS,
): boolean {
  const scanner = new DartScanner(text);
  let token = scanner.scan();
  let last: Token | undefined;
  let secondLast: Token | undefined;
  let braces = 0;
  let brackets = 0;
  let parens = 0;
  let argumentContext = false;
  // Nesting at which the current argument started: the argument ends at the
  // first terminator at that same depth.
  let contextBraces = 0;
  let contextBrackets = 0;
  let contextParens = 0;
  let annotationContext = false;
  let annotationParens = 0;

  while (token.kind !== TokenKind.EndOfFile && token.start < offset) {
    if (
      last?.kind === TokenKind.Identifier &&
      token.kind === TokenKind.Colon &&
      argumentNames.has(text.slice(last.start, last.end))
    ) {
      argumentContext = true;
      contextBraces = braces;
      contextBrackets = brackets;
      contextParens = parens;
      secondLast = last;
      last = token;
      token = scanner.scan();
      continue;
    }
    if (
      argumentContext &&
      braces === contextBraces &&
      brackets === contextBrackets &&
      parens === contextParens &&
      (token.kind === TokenKind.Comma ||
        token.kind === TokenKind.Semicolon ||
        token.kind === TokenKind.CloseParen ||
        token.kind === TokenKind.CloseBrace)
    ) {
      argumentContext = false;
    }

    if (
      secondLast?.kind === TokenKind.At &&
      last?.kind === TokenKind.Identifier &&
      token.kind === TokenKind.OpenParen &&
      annotationNames.has(text.slice(last.start, last.end))
    ) {
      annotationContext = true;
      annotationParens = parens;
    }
    if (annotationContext && token.kind === TokenKind.CloseParen && parens === annotationParens + 1) {
      annotationContext = false;
    }

    switch (token.kind) {
      case TokenKind.OpenBracket:
        brackets++;
        break;
      case TokenKind.OpenBrace:
        braces++;
        break;
      case TokenKind.OpenParen:
        parens++;
        break;
      case TokenKind.CloseBracket:
        brackets--;
        break;
      case TokenKind.CloseBrace:
        braces--;
        break;
      case TokenKind.CloseParen:
        parens--;
        break;
    }

    if (
      (argumentContext || annotationContext) &&
      token.kind === TokenKind.String &&
      isCursorInToken(token, offset)
    ) {
      return true;
    }

    secondLast = last;
    last = token;
    token = scanner.scan();
  }
  return false;
}

/** Whether [offset] is inside any Dart string literal. */
export function isInsideAnyStringLiteral(text: string, offset: number): boolean {
  const scanner = new DartScanner(text);
  let token = scanner.scan();
  while (token.kind !== TokenKind.EndOfFile && token.start < offset) {
    if (token.kind === TokenKind.String && isCursorInToken(token, offset)) {
      return true;
    }
    token = scanner.scan();
  }
  return false;
}

function isDart(document: vscode.TextDocument): boolean {
  return document.languageId === 'dart' || document.uri.path.endsWith('.dart');
}

/**
 * True for non-Dart documents (external templates), and for positions inside
 * the ngx strings of a Dart document.
 */
export function isNotDartOrSupportedAnnotationField(
  document: vscode.TextDocument,
  position: vscode.Position,
): boolean {
  if (!isDart(document)) {
    return true;
  }
  return isInsideNgxStringLiteral(document.getText(), document.offsetAt(position));
}

/** Like [isNotDartOrSupportedAnnotationField], for either end of a range. */
export function isNotDartOrSupportedAnnotationRange(
  document: vscode.TextDocument,
  range: vscode.Range,
): boolean {
  return (
    isNotDartOrSupportedAnnotationField(document, range.start) ||
    isNotDartOrSupportedAnnotationField(document, range.end)
  );
}

/** True for non-Dart documents, and for positions inside a Dart string. */
export function isInsideStringLiteral(
  document: vscode.TextDocument,
  position: vscode.Position,
): boolean {
  if (!isDart(document)) {
    return true;
  }
  return isInsideAnyStringLiteral(document.getText(), document.offsetAt(position));
}
