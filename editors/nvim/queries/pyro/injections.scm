; Everything inside `{...}` is Elixir: text, attribute values and the holes
; of directive values.
((expression_value) @injection.content
  (#set! injection.language "elixir"))

((comment) @injection.content
  (#set! injection.language "comment"))
