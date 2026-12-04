defmodule Pyro.Credo.DslErrorLocation do
  @moduledoc """
  Every DSL error carries the most specific source annotation, so editors
  and language servers show it at the right position.

  The check covers files that mention `Pyro.Dsl.Error`, `Spark.Dsl` or
  `Spark.Error.DslError`. It reports:

    * a `raise`, `exception/1` or struct of `Spark.Error.DslError` outside
      `Pyro.Dsl.Error`. Use `Pyro.Dsl.Error.raise!/1` or `build/1`.
    * a `Pyro.Dsl.Error.raise!/1`, `build/1`, `format/1` or `to_map/1` call
      with a literal keyword list that has no `:code`, `:location` or `:why`.
    * a `location:` value that does not come from a `Pyro.Dsl.Error`
      location helper. Allowed values are a helper call, a variable, a field
      access such as `node.location`, an access such as `locations[key]`, a
      local function whose name ends in `_location`, and `a || b` of allowed
      values. `nil` is reported.
    * any raw Spark annotation read, such as `Spark.Dsl.Entity.anno/1` or
      `Spark.Dsl.Transformer.get_section_anno/2`, outside `Pyro.Dsl.Error`.
      The helpers apply the order of preference, so raw reads skip it.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Build DSL error locations with the helpers in `Pyro.Dsl.Error`:
      `source_location/4`, `property_location/2`, `entity_location/1`,
      `option_location/3`, `section_location/2`, `use_location/1` and
      `component_location/2`. Spark emits a positioned diagnostic only when
      an error has a location, so a missing or coarse location hides the
      error from language servers.
      """
    ]

  @helpers ~w(source_location property_location entity_location option_location section_location use_location component_location)a
  @error_functions ~w(raise! build format to_map)a
  @raw_reads [
    {[:Spark, :Dsl, :Entity], :anno},
    {[:Spark, :Dsl, :Entity], :property_anno},
    {[:Spark, :Dsl, :Transformer], :get_section_anno},
    {[:Spark, :Dsl, :Transformer], :get_opt_anno},
    {[:Transformer], :get_section_anno},
    {[:Transformer], :get_opt_anno},
    {[:Spark, :Dsl, :Extension], :get_section_anno},
    {[:Spark, :Dsl, :Extension], :get_opt_anno}
  ]
  @owner "lib/pyro/dsl/error.ex"

  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    # Only code that builds DSL errors or reads Spark state is in scope. A
    # `location:` key elsewhere, such as a template assign, means something else.
    source = SourceFile.source(source_file)
    in_scope? = String.contains?(source, ["Pyro.Dsl.Error", "Spark.Dsl", "Spark.Error.DslError"])

    if String.ends_with?(source_file.filename, @owner) or not in_scope? do
      []
    else
      Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
    end
  end

  # Struct defaults are not error locations.
  defp traverse({:defstruct, meta, _args}, issues, _issue_meta), do: {{:defstruct, meta, []}, issues}

  defp traverse({:raise, meta, [{:__aliases__, _, [:Spark, :Error, :DslError]} | _]} = ast, issues, issue_meta),
    do: {ast, [issue(issue_meta, "Raise DSL errors with `Pyro.Dsl.Error.raise!/1`.", meta) | issues]}

  defp traverse({{:., meta, [{:__aliases__, _, [:Spark, :Error, :DslError]}, :exception]}, _, _} = ast, issues, issue_meta),
    do: {ast, [issue(issue_meta, "Build DSL errors with `Pyro.Dsl.Error.build/1`.", meta) | issues]}

  defp traverse({:%, meta, [{:__aliases__, _, [:Spark, :Error, :DslError]}, {:%{}, _, fields}]} = ast, issues, issue_meta)
       when fields != [] do
    {ast, [issue(issue_meta, "Build DSL errors with `Pyro.Dsl.Error.build/1`.", meta) | issues]}
  end

  defp traverse({{:., meta, [{:__aliases__, _, parts}, fun]}, _, _} = ast, issues, issue_meta)
       when fun in [:anno, :property_anno, :get_section_anno, :get_opt_anno] do
    if {parts, fun} in @raw_reads do
      message = "Read annotations through the `Pyro.Dsl.Error` location helpers, not `#{Enum.join(parts, ".")}.#{fun}`."
      {ast, [issue(issue_meta, message, meta) | issues]}
    else
      {ast, issues}
    end
  end

  defp traverse({{:., meta, [alias, fun]}, _, [opts]} = ast, issues, issue_meta) when fun in @error_functions and is_list(opts) do
    if error_module?(alias) and Keyword.keyword?(opts) do
      missing = Enum.reject([:code, :location, :why], &Keyword.has_key?(opts, &1))

      new =
        if missing == [],
          do: [],
          else: [issue(issue_meta, "The DSL error has no #{Enum.map_join(missing, ", ", &inspect/1)}.", meta)]

      {ast, new ++ issues}
    else
      {ast, issues}
    end
  end

  defp traverse({:location, value} = ast, issues, issue_meta) do
    if allowed?(value) do
      {ast, issues}
    else
      message =
        "`location:` must come from a `Pyro.Dsl.Error` location helper, not `#{Macro.to_string(value) |> String.slice(0, 60)}`."

      {ast, [issue(issue_meta, message, line_of(value)) | issues]}
    end
  end

  defp traverse(ast, issues, _issue_meta), do: {ast, issues}

  defp allowed?({:||, _, [a, b]}), do: allowed?(a) and allowed?(b)
  defp allowed?({:&&, _, [_guard, b]}), do: allowed?(b)
  defp allowed?({:__block__, _, [inner]}), do: allowed?(inner)
  defp allowed?({{:., _, [alias, fun]}, _, _}) when fun in @helpers, do: error_module?(alias)
  defp allowed?({{:., _, [Access, :get]}, _, [container, _key]}), do: allowed?(container)

  defp allowed?({{:., _, [_, field]}, meta, []}) when is_atom(field),
    do: Keyword.get(meta, :no_parens, false)

  defp allowed?({name, _, context}) when is_atom(name) and is_atom(context), do: true

  # A local helper, such as `step_location(dsl, step, column)`. Raw
  # annotation reads inside it are reported on their own.
  defp allowed?({name, _, args}) when is_atom(name) and is_list(args),
    do: String.ends_with?(Atom.to_string(name), "_location")

  defp allowed?(_), do: false

  defp error_module?({:__aliases__, _, parts}), do: parts in [[:Error], [:Pyro, :Dsl, :Error]]
  defp error_module?(_), do: false

  defp line_of({_, meta, _}) when is_list(meta), do: meta
  defp line_of(_), do: []

  defp issue(issue_meta, message, meta) do
    format_issue(issue_meta, message: message, trigger: "location", line_no: Keyword.get(meta, :line))
  end
end
