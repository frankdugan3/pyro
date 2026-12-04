defmodule Pyro.Formatter.Kind do
  @moduledoc """
  The behaviour of one kind of Pyro formatting.

  `Pyro.Formatter` keeps a list of kind modules. It sends each input to the
  kind that declares its sigil or file extension.
  """

  @doc """
  Returns the sigils and extensions that the kind formats, for example `[sigils: [:CSS]]`.
  """
  @callback features() :: keyword()

  @doc """
  Formats the source. Returns the source unchanged when it cannot parse it.

  The options are the `mix format` options. With `migrate: true`, the kind
  also applies its migrations.
  """
  @callback format(source :: String.t(), opts :: keyword()) :: String.t()
end
