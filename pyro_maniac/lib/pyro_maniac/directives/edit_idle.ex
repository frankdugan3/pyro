defmodule PyroManiac.Directives.EditIdle do
  @moduledoc """
  `:pm-edit-idle` says how long a Card edits without input before it asks
  "Still editing?".

      :pm-edit-idle="30m"

  The value is a duration: a whole number and `s`, `m` or `h` (`90s`,
  `30m`, `1h`). The default is 15 minutes. A minute after the question,
  an edit without an answer ends, and its values stay as a draft with
  `:pm-draft="recover"`.

  **Where:** beside `:pm-form` on a component that edits its record in
  place (an `editable` declaration, such as `Pyro.Components.Card`).

  **Example** (Brewery, `pages/supplier_page.ex`):

      <Card title="The supplier" :pm-form={update(supplier)} :pm-draft="recover" :pm-edit-idle="30m">

  **Errors:** no `:pm-form` beside it; a `:pm-form` on a component
  without `editable`; a value that is not a duration.

  **Runtime:** `form.tsx` (`editable.idle`).

  **LiveView:** not lowered yet.
  """
  use PyroManiac.Directive,
    name: :"edit-idle",
    syntax: PyroManiac.Template.Ash.DurationSyntax,
    on: [:component],
    group: :actions,
    host: [:form],
    runtime: ["form.tsx"],
    doc:
      "How long a Card (`:pm-form`) edits without input before it asks \"Still editing?\": `30m`, `90s`, `1h`; 15 minutes by default."

  alias Pyro.Template.Component

  import PyroManiac.Directive, only: [error: 2]

  @impl true
  def check(d, node, _env) do
    cond do
      not Enum.any?(node.ext, &(&1.name == :form)) ->
        {:error, [error(d, "`:pm-edit-idle` belongs beside `:pm-form` on a Card.")]}

      not editable?(node) ->
        {:error,
         [
           error(
             d,
             "`:pm-edit-idle` is for a component that edits its record in place (`editable`, such as a Card); this form is always open."
           )
         ]}

      true ->
        {:ok, node}
    end
  end

  defp editable?(%Component{module: module}),
    do: Pyro.Component.component?(module) and Pyro.Component.Info.editable(module) != nil

  defp editable?(_node), do: false

  @impl true
  def solid(_d, node, _ctx), do: %{node: node}
end
