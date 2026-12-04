# The exemplars of pyro's emitter tests (`../pyro/test/support/exemplars`):
# one small component for each lowering feature. They name their design
# file relative to their own directory, so they compile from here. A family
# root reads its members, so the members (`*_item.ex`) come first. The
# template extension of `Pyro.Exemplars.WithExtension` comes before them all.
Code.require_file(Path.expand("../../pyro/test/support/extension.ex", __DIR__))
exemplars = Path.expand("../../pyro/test/support/exemplars", __DIR__)

for file <-
      exemplars
      |> Path.join("*.ex")
      |> Path.wildcard()
      |> Enum.sort_by(&{not String.ends_with?(&1, "_item.ex"), &1}),
    do: Code.require_file(file)

# The fixture app (`../pyro/test/support/app`): a library of exemplars, an
# app of it, and the app's components, in the order that they need.
app = Path.expand("../../pyro/test/support/app", __DIR__)

for file <- ~w(extension library ui batch_row batch_list),
    do: Code.require_file(Path.join(app, file <> ".ex"))

ExUnit.start()
