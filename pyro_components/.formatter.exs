[
  import_deps: [:pyro],
  plugins: [Spark.Formatter, Pyro.Formatter],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]
]
