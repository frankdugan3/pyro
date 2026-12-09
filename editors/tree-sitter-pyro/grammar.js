/**
 * @file ~PYRO template grammar for tree-sitter
 *
 * ~PYRO is the template language of Pyro: the content of the `~PYRO` sigil
 * (`Pyro.Template.Parser` is the parser this grammar follows). It is
 * HTML-like, with:
 *
 *   - `{...}` expressions holding Elixir, as text and as attribute values
 *   - component tags named by module or short name (`<DataTable>`,
 *     `<Pyro.Components.Badge>`)
 *   - fragment calls (`<.row />`), slot entries (`<:col>...</:col>`) and slot
 *     outlets (`<:slot name="leading" />`)
 *   - directives, attributes whose name starts with `:` (`:if={...}`,
 *     `:else`, `:for={x <- xs}`, `:pm-read="... {hole} ..."`); a quoted
 *     directive value may hold `{...}` holes
 *
 * Elements nest, so folds, indents and node-wise selection have a tree to
 * walk. The Elixir is left to injections (queries/pyro/injections.scm).
 */

/// <reference types="tree-sitter-cli/dsl" />
// @ts-check

// Elements that are closed by their start tag alone (`@void` in the parser).
const VOID_ELEMENTS = [
  "area",
  "base",
  "br",
  "col",
  "embed",
  "hr",
  "img",
  "input",
  "link",
  "meta",
  "source",
  "track",
  "wbr",
];

module.exports = grammar({
  name: "pyro",

  extras: (_) => [/\s+/],

  rules: {
    template: ($) => repeat($._node),

    _node: ($) =>
      choice(
        $.comment,
        $.element,
        $.expression,
        $.entity,
        $.text,
        // A `<` that starts no tag (`a < b`) is text, as in the parser.
        alias($._stray_char, $.text),
      ),

    // ------------------------------------------------------------- elements

    element: ($) =>
      choice(
        seq($.start_tag, repeat($._node), $.end_tag),
        $.self_closing_tag,
        // Void elements have no end tag, but are otherwise ordinary start tags.
        alias($._void_tag, $.start_tag),
      ),

    start_tag: ($) => seq("<", $._tag_name, repeat($._attribute), ">"),

    self_closing_tag: ($) => seq("<", $._tag_name, repeat($._attribute), "/>"),

    end_tag: ($) => seq("</", $._tag_name, ">"),

    _void_tag: ($) =>
      seq(
        "<",
        alias($._void_tag_name, $.tag_name),
        repeat($._attribute),
        ">",
      ),

    _tag_name: ($) =>
      choice($.tag_name, $.component_name, $.fragment_name, $.slot_name),

    // HTML elements: lowercase, with dashes for custom elements.
    tag_name: (_) => /[a-z][a-z0-9]*(-[a-z0-9]+)*/,

    // Void names outrank `tag_name` on equal-length matches, so `<br>` is
    // never left waiting for a `</br>`.
    _void_tag_name: (_) => token(prec(1, choice(...VOID_ELEMENTS))),

    // A component: a module alias or a library's short name.
    component_name: (_) => /[A-Z][A-Za-z0-9_]*(\.[A-Z][A-Za-z0-9_]*)*/,

    // A fragment call, `<.row />`.
    fragment_name: (_) => /\.[a-z_][a-z0-9_]*/,

    // A slot entry, `<:col>`, or the slot outlet, `<:slot>`.
    slot_name: (_) => /:[a-z_][a-z0-9_]*/,

    // ----------------------------------------------------------- attributes

    _attribute: ($) => choice($.attribute, $.directive),

    attribute: ($) =>
      seq($.attribute_name, optional(seq("=", $._attribute_value))),

    attribute_name: (_) => /[A-Za-z0-9_@.-][A-Za-z0-9_@.:-]*/,

    _attribute_value: ($) => choice($.quoted_attribute_value, $.expression),

    // The parser ends a quoted value at the first matching quote: no escapes.
    quoted_attribute_value: ($) =>
      choice(
        seq('"', optional(alias(/[^"]+/, $.attribute_value)), '"'),
        seq("'", optional(alias(/[^']+/, $.attribute_value)), "'"),
      ),

    // Pyro's directives and those of template extensions: `:if`, `:pm-read`.
    directive: ($) =>
      seq($.directive_name, optional(seq("=", $._directive_value))),

    directive_name: (_) => /:[A-Za-z0-9_@.:-]+/,

    _directive_value: ($) => choice($.quoted_directive_value, $.expression),

    // A directive with a custom syntax (`Pyro.Template.Syntax`) takes quoted
    // text with `{...}` holes: `:pm-read="tests <- Test.read where {f}"`.
    quoted_directive_value: ($) =>
      choice(
        seq(
          '"',
          repeat(
            choice($.expression, alias(/[^"{]+/, $.directive_value)),
          ),
          '"',
        ),
        seq(
          "'",
          repeat(
            choice($.expression, alias(/[^'{]+/, $.directive_value)),
          ),
          "'",
        ),
      ),

    // ---------------------------------------------------------- expressions

    expression: ($) => seq("{", optional($.expression_value), "}"),

    // The Elixir inside `{...}`. Braces and strings are tracked by hidden
    // rules, so `expression_value` has no named children: the injection
    // covers its whole range, nested maps and all.
    expression_value: ($) => repeat1($._expression_part),

    _expression_part: ($) =>
      choice(
        token(prec(-1, /[^{}"]+/)),
        token(prec(-1, /"([^"\\]|\\.)*"/)),
        seq("{", repeat($._expression_part), "}"),
      ),

    // ---------------------------------------------------------------- atoms

    comment: (_) =>
      token(seq("<!--", repeat(choice(/[^-]/, /-[^-]/, /--[^>]/)), "-->")),

    entity: (_) =>
      token(
        prec(
          1,
          /&(#([0-9]{1,7}|[xX][0-9a-fA-F]{1,6})|[A-Za-z][A-Za-z0-9]{0,30});/,
        ),
      ),

    // Text runs up to a `<` or a `{`; it keeps its inner whitespace.
    text: (_) => /[^<{&\s]([^<{&]*[^<{&\s])?/,

    // `<` before anything that cannot start a tag, or a lone `&`.
    _stray_char: (_) => token(prec(-2, choice(/<[^A-Za-z.:\/!{]/, "&"))),
  },
});
