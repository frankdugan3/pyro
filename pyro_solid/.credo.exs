%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/", "mix.exs"], excluded: ["deps/", "_build/"]},
      requires: ["../pyro/credo/no_spec.ex", "../pyro/credo/dsl_error_location.ex"],
      strict: true,
      checks: %{
        extra: [
          {Pyro.Credo.NoSpec, []},
          {Pyro.Credo.DslErrorLocation, [files: %{excluded: ["test/"]}]}
        ],
        disabled: [{Credo.Check.Readability.Specs, []}]
      }
    }
  ]
}
