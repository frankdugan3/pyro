# The Studio browser code: assets/studio/*.ts, built into priv/static/studio/*.js.
ts_build =
  "mix pyro.ts.build #{Enum.join(Path.wildcard("assets/studio/*.ts"), " ")} " <>
    "--outdir priv/static/studio --outbase assets/studio"

[
  parallel: true,
  tools: [
    {:compiler, "mix compile --warnings-as-errors"},
    {:formatter, "mix format --check-formatted"},
    {:credo, "mix credo --strict"},
    {:sobelow, "mix sobelow --config", detect: [{:package, :sobelow}]},
    {:deps_audit, "mix deps.audit", detect: [{:package, :mix_audit}]},
    {:unused_deps, "mix deps.unlock --check-unused"},
    {:dialyzer, false},
    {:ex_unit, "mix test"},
    {:ts_build, ts_build <> " --check"},
    {:tsc, "mix pyro.tsc --project assets/tsconfig.json"},
    # The pure browser helpers. Needs node on PATH.
    {:node_test, "node --test test/js/*.test.mjs", detect: [{:file, "test/js"}]}
  ]
]
