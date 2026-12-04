[
  parallel: true,
  tools: [
    {:compiler, "mix compile --warnings-as-errors"},
    {:formatter, "mix format --check-formatted"},
    {:credo, "mix credo --strict"},
    {:unused_deps, "mix deps.unlock --check-unused"},
    {:deps_audit, "mix deps.audit"},
    {:ex_doc, "mix docs --warnings-as-errors"},
    {:dialyzer, false},
    {:ex_unit, "mix test"}
  ]
]
