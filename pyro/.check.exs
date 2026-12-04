[
  parallel: true,
  tools: [
    {:compiler, "mix compile --warnings-as-errors"},
    {:formatter, "mix format --check-formatted"},
    {:spark_formatter, "mix spark.formatter --check", detect: [{:package, :spark}]},
    {:spark_cheat_sheets,
     "mix spark.cheat_sheets --check --extensions Pyro.Component.Dsl,Pyro.Library.Dsl"},
    {:credo, "mix credo --strict"},
    {:ex_doc, "mix docs --warnings-as-errors"},
    {:ste, "mix pyro.ste --strict"},
    {:pyro_errors, "mix pyro.errors"},
    {:recover_js, "mix pyro.ts.build priv/ts/recover.ts --outdir priv/js --check"},
    {:deps_audit, "mix deps.audit"},
    {:unused_deps, "mix deps.unlock --check-unused"},
    {:dialyzer, false},
    {:ex_unit, "mix test"}
  ]
]
