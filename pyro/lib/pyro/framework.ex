defmodule Pyro.Framework do
  @moduledoc """
  The behaviour of a framework adapter.

  A library lists its adapters in `frameworks:`. `mix pyro.gen` runs the
  emitters of each one after the core emitters, and
  `Pyro.Library.Info.check/1` runs its checks. A check reports a component
  feature that the adapter cannot lower.
  """

  @doc "The framework name, such as `:live_view`."
  @callback name() :: atom()

  @doc "The emitters that generate the framework output."
  @callback emitters() :: [module()]

  @doc "Checks every component. Returns error keyword lists for `Pyro.Dsl.Error.build/1`."
  @callback check(library :: struct()) :: [keyword()]

  @doc """
  The files of an app's components (`Pyro.App.files/2`): `[{path,
  contents}]`, each path in the app's output directory for the framework.
  `app` is the `%Pyro.App{}` config and `components` the IRs. Optional: a
  framework without it emits no app.
  """
  @callback app_files(app :: struct(), components :: [struct()]) :: [{String.t(), iodata()}]

  @optional_callbacks app_files: 2
end
