; ~PYRO. Captures follow Pyro.Template.Highlight, so nvim and Studio agree.

[
  "<"
  "</"
  ">"
  "/>"
] @tag.delimiter

(tag_name) @tag

; `<DataTable>`, `<Pyro.Components.Badge>`
(component_name) @type

; `<.row />`
(fragment_name) @function

; `<:col>` is a slot entry; `<:slot>` is the slot outlet.
(slot_name) @tag.builtin

((slot_name) @keyword.directive
  (#eq? @keyword.directive ":slot"))

(attribute_name) @tag.attribute

(directive_name) @keyword.directive

((directive_name) @keyword.conditional
  (#any-of? @keyword.conditional ":if" ":else"))

((directive_name) @keyword.repeat
  (#eq? @keyword.repeat ":for"))

"=" @operator

(quoted_attribute_value) @string

(quoted_directive_value
  [
    "\""
    "'"
  ] @string)

(directive_value) @string.special

(expression
  [
    "{"
    "}"
  ] @punctuation.special)

(entity) @character.special

(comment) @comment @spell

(text) @spell
