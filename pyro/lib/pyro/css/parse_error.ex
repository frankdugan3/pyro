defmodule Pyro.CSS.ParseError do
  @moduledoc """
  A CSS syntax error. `message` is one sentence. `line` and `column` give the
  start of the problem in the source.
  """

  defexception [:message, :line, :column]

  @impl true
  def message(%__MODULE__{message: message, line: line, column: column}) do
    "#{message} (line #{line}, column #{column})"
  end
end
