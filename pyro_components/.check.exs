[
  parallel: true,
  tools: [
    {:compiler, "mix compile --warnings-as-errors"},
    {:formatter, "mix format --check-formatted"},
    {:credo, "mix credo --strict"},
    {:ste, "mix pyro.ste --strict --glossary ../pyro/documentation/glossary.md"},
    {:pyro_gen, "mix pyro.gen --check"},
    {:unused_deps, "mix deps.unlock --check-unused"},
        {:deps_audit, "mix deps.audit"},
    {:dialyzer, false},
    {:ex_unit, "mix test"}
  ]
]
