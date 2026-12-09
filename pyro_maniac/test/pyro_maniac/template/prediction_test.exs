defmodule PyroManiac.Template.PredictionTest do
  # The prediction of an update (`PyroManiac.Template.Ash.Prediction`): what
  # the client shows until the action answers, from Ash's introspection.
  use ExUnit.Case, async: true

  alias PyroManiac.Fixtures.Brew
  alias PyroManiac.Template.Ash.Prediction

  doctest PyroManiac.Template.Ash.Prediction

  test "an update predicts its accepted attributes, the arguments named like attributes, and fixed values" do
    assert Prediction.of(Brew.Batch, :reschedule) == %{
             inputs: %{"brewDate" => "brewDate"},
             values: %{"stage" => "planned"},
             labels: %{"brewDate" => "Brew date", "stage" => "Stage"}
           }

    assert Prediction.of(Brew.Batch, :dump).inputs == %{"notes" => "notes"}
  end

  test "the template binds more inputs to fields; the action's own mapping wins" do
    assert Prediction.of(Brew.Batch, :reschedule, %{
             "finish" => "packageDate",
             "brewDate" => "notes"
           }) == %{
             inputs: %{"brewDate" => "brewDate", "finish" => "packageDate"},
             values: %{"stage" => "planned"},
             labels: %{
               "brewDate" => "Brew date",
               "packageDate" => "Package date",
               "stage" => "Stage"
             }
           }
  end

  test "an update of its own changes, a create and a read predict nothing" do
    assert Prediction.of(Brew.Batch, :advance) == nil
    assert Prediction.of(Brew.Batch, :create) == nil
    assert Prediction.of(Brew.Batch, :read) == nil
  end

  test "the prediction as TypeScript: its labels in the page's locale" do
    assert Prediction.ts(Prediction.of(Brew.Batch, :reschedule)) ==
             ~s|{ inputs: {"brewDate":"brewDate"}, values: {"stage":"planned"}, labels: { "brewDate": pyroManiacT("Brew date"), "stage": pyroManiacT("Stage") } }|

    assert Prediction.ts(nil) == nil
  end
end
