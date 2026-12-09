defmodule PyroManiac.Template.Ash.Functions do
  @moduledoc """
  The Expr functions of pyro_maniac's templates (`Pyro.Expr.Function`),
  which `PyroManiac.Template.Ash.functions/0` brings into every template
  that uses the extension:

    * `pm_text(value)`: a value as text, as a `:pm-column` column shows
      it: an enum value by its label (`pm_text(batch.stage)` is
      "Fermenting"), a boolean as "Yes" or "No", a date or a date-time
      formatted, a number in the locale, a record by its label;
    * `pm_label(:field)`: a field's label, humanized as a `:pm-column`
      column's header is (`pm_label(:brew_date)` is "Brew date");
    * `pm_action_of(form)`: the action of a form's values, in a fragment
      of several actions (`:if={pm_action_of(form) == :update}`): a
      function, so it cannot clash with an input.

  Their names carry the prefix of the extension (`pm_`), as its directives
  do (`Pyro.Template.Extension`, "The prefix").

  Both are typed at compile time: `pm_text` learns the kind of its value from
  the resource's field when the value is one (`batch.brew_date` is a
  `date`, `batch.stage` an enum with its labels), else from its template
  type. In Solid, `PyroManiacProvider` formats the value with the page's
  presenter (its locale, time zone and messages); without the provider,
  the function gives plain text.
  """

  alias PyroManiac.Template.Ash.Schema

  @doc "The function modules."
  def functions,
    do: [
      PyroManiac.Template.Ash.Functions.Text,
      PyroManiac.Template.Ash.Functions.Label,
      PyroManiac.Template.Ash.Functions.ActionOf
    ]

  @doc false
  # The kind of a typed value and the labels of an enum's values, flat
  # (`["fermenting", "Fermenting", ...]`): from the resource's field when
  # the value is one, else from its type.
  def kind(typed) do
    case field_kind(typed) do
      nil -> type_kind(Pyro.Template.Types.base(Pyro.Template.Types.type_of(typed)))
      kind -> kind
    end
  end

  defp field_kind({:field, _type, subject, key}) when is_atom(key) do
    with resource when resource != nil <- Schema.resource_of(Pyro.Template.Types.type_of(subject)),
         %{type: type} = field <- Ash.Resource.Info.field(resource, key) do
      ash_kind(Ash.Type.get_type(type), Map.get(field, :constraints) || [])
    else
      _ -> nil
    end
  end

  defp field_kind(_typed), do: nil

  @doc false
  # The kind and the labels of a field of a resource, as `kind/1` gives
  # them (`{"enum", ["brewing", "Brewing", ...]}`); nil for an unknown field.
  def resource_field_kind(resource, key) do
    case Ash.Resource.Info.field(resource, key) do
      %{type: type} = field ->
        ash_kind(Ash.Type.get_type(type), Map.get(field, :constraints) || []) || {"string", []}

      _ ->
        nil
    end
  end

  defp ash_kind(Ash.Type.Date, _), do: {"date", []}
  defp ash_kind(Ash.Type.Time, _), do: {"time", []}

  defp ash_kind(type, _)
       when type in [
              Ash.Type.UtcDatetime,
              Ash.Type.UtcDatetimeUsec,
              Ash.Type.DateTime,
              Ash.Type.NaiveDatetime
            ],
       do: {"datetime", []}

  defp ash_kind(type, constraints) do
    case PyroManiac.Localize.meaning(type, constraints) do
      nil -> type_kind_of(type, constraints)
      meaning -> meaning_kind(meaning)
    end
  end

  # A meaning (ash_localize) as a kind; its parameter in the labels:
  # `{"unit", ["liter"]}`, `{"rating", ["5"]}`.
  defp meaning_kind({:unit, unit}), do: {"unit", [to_string(unit)]}
  defp meaning_kind(:percent), do: {"percent", []}

  defp meaning_kind({:rating, out_of}),
    do: {"rating", if(out_of, do: [to_string(out_of)], else: [])}

  defp meaning_kind(code), do: {Atom.to_string(code), []}

  defp type_kind_of(type, constraints) do
    case PyroManiac.Types.type(type, constraints) do
      {:enum, values} -> {"enum", enum_labels(type, values)}
      nil -> nil
      t -> type_kind(t)
    end
  end

  defp type_kind({:enum, values}), do: {"enum", enum_labels(nil, values)}
  defp type_kind(:boolean), do: {"boolean", []}
  defp type_kind(t) when t in [:integer, :float, :decimal], do: {Atom.to_string(t), []}

  defp type_kind({:map, _} = t),
    do: if(Schema.resource_of(t), do: {"record", []}, else: {"string", []})

  defp type_kind(_), do: {"string", []}

  defp enum_labels(type, values) do
    Enum.flat_map(values, fn value ->
      [to_string(value), enum_label(type, value)]
    end)
  end

  defp enum_label(type, value) do
    label =
      if is_atom(type) and type != nil and Code.ensure_loaded?(type) and
           function_exported?(type, :label, 1),
         do: type.label(value)

    if is_binary(label) and label != "", do: label, else: humanize(value)
  end

  @doc false
  # As `PyroManiac.Template.Ash.Lists.humanize/1`, for atoms and strings.
  def humanize(value) do
    text = value |> to_string() |> String.trim_trailing("?") |> String.replace("_", " ")
    String.upcase(String.slice(text, 0, 1)) <> String.slice(text, 1..-1//1)
  end
end

defmodule PyroManiac.Template.Ash.Functions.Text do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :pm_text,
    args: [value: {:var, :t}],
    typed_args: [kind: :string, labels: {:list, :string}],
    returns: :string,
    doc:
      "A value as text, as a `:pm-column` column shows it: an enum value by its label, a boolean as Yes or No, a date formatted, a record by its label. `pm_text(batch.stage)`."

  examples [
    {[:fermenting, "enum", ["fermenting", "In the tank"]], "In the tank"},
    {["dry_hopping", "enum", []], "Dry hopping"},
    {[true, "boolean", []], "Yes"},
    {[nil, "string", []], ""},
    {["IPA", "string", []], "IPA"},
    {[%{label: "B-1"}, "record", []], "B-1"}
  ]

  @doc false
  def typed_args([value]) do
    {kind, labels} = PyroManiac.Template.Ash.Functions.kind(value)
    [kind, labels]
  end

  def elixir(nil, _kind, _labels), do: ""

  def elixir(value, "enum", labels) do
    key = to_string(value)

    labels
    |> Enum.chunk_every(2)
    |> Enum.find_value(fn
      [^key, label] -> label
      _ -> nil
    end)
    |> Kernel.||(
      key
      |> String.replace("_", " ")
      |> then(&(String.upcase(String.slice(&1, 0, 1)) <> String.slice(&1, 1..-1//1)))
    )
  end

  def elixir(value, "boolean", _labels), do: if(value in [true, "true"], do: "Yes", else: "No")
  def elixir(%{label: label}, "record", _labels), do: to_string(label)
  def elixir(value, _kind, _labels), do: to_string(PyroManiac.Localize.plain(value))

  def typescript,
    do: ~S"""
    (value: unknown, kind: string, labels: string[]): string => {
      const present = (globalThis as { __pyroManiacText?: (value: unknown, kind: string, labels: string[]) => string })
        .__pyroManiacText;
      if (present) return present(value, kind, labels);
      if (value === null || value === undefined) return "";
      if (kind === "enum") {
        const key = String(value);
        for (let i = 0; i < labels.length; i += 2) if (labels[i] === key) return labels[i + 1];
        const text = key.replace(/_/g, " ");
        return text.charAt(0).toUpperCase() + text.slice(1);
      }
      if (kind === "boolean") return value === true || value === "true" ? "Yes" : "No";
      if (kind === "record" && typeof value === "object") return String((value as { label?: unknown }).label ?? "");
      return String(value);
    }
    """
end

defmodule PyroManiac.Template.Ash.Functions.Label do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :pm_label,
    args: [field: {:var, :t}],
    typed_args: [text: {:optional, :string}],
    returns: :string,
    doc:
      "A field's label, humanized as a `:pm-column` column's header is: `pm_label(:brew_date)` is \"Brew date\"."

  examples [{[:brew_date, "Brew date"], "Brew date"}, {["late?", nil], "Late"}]

  @doc false
  def typed_args([{:lit, {:enum, _}, field}]) when is_atom(field),
    do: [PyroManiac.Template.Ash.Functions.humanize(field)]

  def typed_args([_field]), do: [nil]

  def elixir(_field, text) when is_binary(text), do: text

  def elixir(field, nil) do
    text = field |> to_string() |> String.trim_trailing("?") |> String.replace("_", " ")
    String.upcase(String.slice(text, 0, 1)) <> String.slice(text, 1..-1//1)
  end

  def typescript,
    do: ~S"""
    (field: unknown, text: string | undefined): string => {
      if (text !== undefined && text !== null) return text;
      const name = String(field).replace(/\?$/, "").replace(/_/g, " ");
      return name.charAt(0).toUpperCase() + name.slice(1);
    }
    """
end

defmodule PyroManiac.Template.Ash.Functions.ActionOf do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :pm_action_of,
    args: [form: {:map, [__form__: {:var, :a}]}],
    returns: {:var, :a},
    doc:
      "The action of a form's values, in a fragment of several actions: `:if={pm_action_of(form) == :update}` shows the inputs that only `update` takes."

  examples [{[%{"$action": "update"}], "update"}, {[%{}], nil}]

  def elixir(form), do: Map.get(form, :"$action")

  def typescript,
    do: ~S"""
    (form: unknown): string | undefined =>
      (form as Record<string, string | undefined> | null | undefined)?.["$action"]
    """
end
