defmodule Pyro.CSS.Token do
  @moduledoc """
  One token from `Pyro.CSS.Tokenizer`.

  The `raw` field holds the exact source text of the token. Printing every
  `raw` in order gives back the source, byte for byte.

  ## Fields

    * `:type` - the token type, for example `:ident`, `:dimension` or `:comment`.
    * `:value` - the decoded value. Escapes are resolved. For numeric tokens
      this is the number, for `:dimension` the unit is in `:unit`.
    * `:raw` - the source text of the token.
    * `:line`, `:column` - the start position, 1-based. The column counts code points.
    * `:offset` - the byte offset of the token in the source.
    * `:flag` - extra type data. `:id` or `:unrestricted` for `:hash`.
      `:integer` or `:number` for numeric tokens. `:unclosed` for a string,
      URL or comment that ends at the end of the input.
    * `:unit` - the unit of a `:dimension`, with escapes resolved.
  """

  defstruct [:type, :value, :raw, :line, :column, :offset, :flag, :unit]
end
