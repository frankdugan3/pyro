%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/", "mix.exs"], excluded: ["deps/", "_build/", "assets/"]},
      # No `@spec`: Elixir's type checker and --warnings-as-errors (section 2 of the plan).
      requires: ["../pyro/credo/no_spec.ex"],
      strict: true,
      checks: %{
        extra: [{Pyro.Credo.NoSpec, []}],
        disabled: [{Credo.Check.Readability.Specs, []}]
      }
    }
  ]
}
