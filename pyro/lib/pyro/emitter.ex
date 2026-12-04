defmodule Pyro.Emitter do
  @moduledoc """
  The behaviour of every emitter.

  An emitter is pure: it reads a `%Pyro.IR.Library{}` and returns the files to
  write, as `{path, contents}` pairs. Paths are relative to the output root.
  `mix pyro.gen` writes only the files that changed.
  """

  @doc "Returns the files for the library."
  @callback emit(library :: struct(), opts :: keyword()) :: [{Path.t(), iodata()}]

  @doc "The core emitters, in the order that `mix pyro.gen` runs them."
  def core do
    [
      Pyro.Emitter.Tokens,
      Pyro.Emitter.CSS,
      Pyro.Emitter.Icons,
      Pyro.Emitter.Stories,
      Pyro.Emitter.Docs
    ]
  end

  @doc "Runs emitters and returns every file, keyed by path."
  def run(library, emitters \\ core(), opts \\ []) do
    Enum.flat_map(emitters, fn emitter -> emitter.emit(library, opts) end)
  end
end
