[
  import_deps: [:phoenix],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  locals_without_parens: [field: 2, field: 3, component: 1, component: 2],
  inputs: [
    "*.{heex,ex,exs}",
    "{config,lib}/**/*.{heex,ex,exs}",
    "test/*.exs",
    "test/{support,pyro_studio}/**/*.{ex,exs}"
  ]
]
