defmodule PyroManiac.Gettext do
  @moduledoc """
  The translations of the texts of PyroManiac: the literal strings of the
  DSL (labels, descriptions, titles, the labels of actions, empty texts,
  prompts, confirmations), the labels that come from names (`:brew_date`
  is "Brew date"), the labels of enum values, and the strings of the
  renderers ("Yes", "Save"). Each is the `msgid` of a message of the
  app's Gettext backend, in the domain `pyro_maniac`, without a
  `msgctxt`:

      config :pyro_maniac, gettext: MyAppWeb.Gettext

  `mix pyro_maniac.gettext.extract` writes the messages into
  `priv/gettext/pyro_maniac.pot`; `mix gettext.merge priv/gettext` makes
  or updates the PO file of each locale.

  On the server (LiveView, the `PyroManiac.Presenter`), `t/2` translates
  in Gettext's locale of the process (the Pyro library's `<Lib>.Live.Locale`
  puts it). A Solid app loads the catalog of the domain from the Pyro
  library's locale plug (`GET /<locale>/pyro_maniac.json`), refer to
  `PyroManiac.Solid`.

  Without a backend, a message is its English text.
  """
  @moduledoc group: "PyroManiac"

  @domain "pyro_maniac"

  # The keys of the DSL's options whose string is a text of the interface.
  @text_keys ~w(label description title empty_text prompt placeholder image_alt moving_label
                confirm destroy_confirm delete_preset_confirm group plural_label)a

  # The keys of the DSL's options whose expression gives a text.
  @expression_keys [:confirm, :destroy_confirm]

  # The strings that PyroManiac builds at run time: the Presenter's, the
  # label of a chip of a group (`PyroManiac.FilterChips`), the errors of an
  # action for a client (`PyroManiac.Bulk.Rpc.error_message/1`), and the
  # series of a chart's measures (`PyroManiac.Template.Ash.Grouped`).
  @runtime [
    "Yes",
    "No",
    "None",
    "Other",
    "Custom filter",
    "You cannot do this.",
    "The action failed.",
    "Count",
    "Total",
    "Average",
    "Lowest",
    "Highest"
  ]

  # The renderers whose own strings (`msgids/0`) are messages of the app
  # when they are loaded: the Solid runtime and its companion.
  @renderers [PyroManiac.Solid]

  @doc """
  The strings that PyroManiac builds at run time, which `msgids/1` lists:
  its own, and those of each loaded renderer (`PyroManiac.Solid.msgids/0`:
  the runtime's `messages.json` and the companion's).
  """
  def runtime_msgids do
    renderers =
      for renderer <- @renderers,
          Code.ensure_loaded?(renderer),
          function_exported?(renderer, :msgids, 0),
          msgid <- renderer.msgids(),
          do: msgid

    @runtime ++ renderers
  end

  @doc """
  Puts the locale of the backend for this process when it is one of the
  backend's known locales (a locale that a client sends, such as the
  `x-pyro-locale` header of the Solid companion). Returns the locale put, or
  `nil`.
  """
  def put_locale(locale) when is_binary(locale) do
    with backend when not is_nil(backend) <- backend(),
         true <- known_locale?(backend, locale) do
      put_backend_locale(backend, locale)
      locale
    else
      _ -> nil
    end
  end

  def put_locale(_locale), do: nil

  if Code.ensure_loaded?(Gettext) do
    defp known_locale?(backend, locale), do: locale in Gettext.known_locales(backend)
    defp put_backend_locale(backend, locale), do: Gettext.put_locale(backend, locale)
  else
    defp known_locale?(_backend, _locale), do: false
    defp put_backend_locale(_backend, _locale), do: :ok
  end

  @doc "The domain of the messages: `\"pyro_maniac\"`."
  def domain, do: @domain

  @doc "The Gettext backend of the app (`config :pyro_maniac, :gettext`), or `nil`."
  def backend, do: Application.get_env(:pyro_maniac, :gettext)

  @doc """
  The text of `msgid` in the locale of the process, with its bindings
  (`%{name}`); the `msgid` itself without a backend or a translation.

      iex> PyroManiac.Gettext.t("Back to %{title}", %{title: "Batches"})
      "Back to Batches"
  """
  def t(msgid, bindings \\ %{})

  def t(msgid, bindings) when is_binary(msgid) do
    case backend() do
      nil -> interpolate(msgid, bindings)
      backend -> translate(backend, msgid, bindings)
    end
  end

  def t(other, _bindings), do: other

  if Code.ensure_loaded?(Gettext) do
    defp translate(backend, msgid, bindings),
      do: Gettext.dgettext(backend, @domain, msgid, Map.new(bindings))
  else
    defp translate(_backend, msgid, bindings), do: interpolate(msgid, bindings)
  end

  defp interpolate(text, bindings) do
    Enum.reduce(bindings, text, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", to_string(value))
    end)
  end

  @doc """
  The `msgid`s of the app `otp_app`, sorted: the texts of its PyroManiac
  modules (navigations, and the resources with a PyroManiac extension: the
  labels of their fields and of their enum values), the texts of the
  templates of its app components with `PyroManiac.Template.Ash`
  (`template_text?/1`), and the strings that PyroManiac builds at run time
  (`runtime_msgids/0`, with the loaded renderers' own strings).
  """
  def msgids(otp_app) do
    modules = otp_app |> PyroManiac.Helpers.app_modules() |> Enum.filter(&dsl?/1)

    {texts, resources} =
      Enum.reduce(modules, {[], MapSet.new()}, fn module, {texts, resources} ->
        if Ash.Resource.Info.resource?(module) do
          {texts, MapSet.put(resources, module)}
        else
          {found, refs} = walk_config(module)
          {found ++ texts, MapSet.union(resources, refs)}
        end
      end)

    resource_texts = Enum.flat_map(resources, &resource_texts/1)

    template_texts =
      otp_app |> PyroManiac.Helpers.app_modules() |> Enum.flat_map(&template_texts/1)

    (runtime_msgids() ++ texts ++ resource_texts ++ template_texts)
    |> Enum.filter(&text?/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp text?(text), do: is_binary(text) and String.trim(text) not in ["", "—", "-"]

  @doc """
  Whether a literal text of an app component's `~PYRO` template is a
  message: a text of the template (`Pyro.Template.Extension.texts/1`: text
  content, the string of a prop with `text?: true`, of an element's
  `title` or `aria-label`, or of `:pm-confirm`) with a letter in it. The
  Solid emitter translates these (`pyroManiacT("Volume")`), and
  `msgids/1` lists them.

      iex> PyroManiac.Gettext.template_text?("Volume")
      true
      iex> PyroManiac.Gettext.template_text?("·")
      false
  """
  def template_text?(text), do: is_binary(text) and String.match?(text, ~r/\p{L}/u)

  # The texts of the template of an app component with the Ash extension
  # (`PyroManiac.Template.Ash`), as the Solid emitter reads them.
  defp template_texts(module) do
    with true <- Code.ensure_loaded?(module),
         true <- function_exported?(module, :persisted, 2),
         true <-
           PyroManiac.Template.Ash in (module.persisted(:pyro_template_extensions, nil) || []),
         %{template: template, fragments: fragments} <- module.persisted(:pyro_ir, nil) do
      nodes = template ++ Enum.flat_map(fragments, fn {_name, f} -> f.nodes end)
      nodes |> Pyro.Template.Extension.texts() |> Enum.filter(&template_text?/1)
    else
      _ -> []
    end
  end

  defp dsl?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :spark_dsl_config, 0) and
      Enum.any?(Spark.extensions(module), &pyro_extension?/1)
  rescue
    _ -> false
  end

  defp pyro_extension?(extension),
    do: extension |> Atom.to_string() |> String.starts_with?("Elixir.PyroManiac.")

  # The texts of the sections of a navigation, and the resources that it
  # names.
  defp walk_config(module) do
    module.spark_dsl_config()
    |> Enum.filter(fn {path, _} -> is_list(path) end)
    |> Enum.reduce({[], MapSet.new()}, fn {_path, section}, acc ->
      acc = walk(Map.get(section, :entities, []), acc)
      walk(Map.get(section, :opts, []), acc)
    end)
  end

  defp walk(%{__struct__: _} = struct, acc) do
    map = Map.from_struct(struct)
    acc = derived_label(map, acc)

    Enum.reduce(map, acc, fn
      {:__spark_metadata__, _}, acc ->
        acc

      {key, text}, {texts, refs} when key in @text_keys and is_binary(text) ->
        {[text | texts], refs}

      {key, %{__struct__: _} = expression}, {texts, refs} when key in @expression_keys ->
        {expression_texts(expression) ++ texts, refs}

      {_key, value}, acc ->
        walk(value, acc)
    end)
  end

  defp walk(list, acc) when is_list(list) do
    Enum.reduce(list, acc, fn
      {key, text}, {texts, refs} when key in @text_keys and is_binary(text) ->
        {[text | texts], refs}

      {key, value}, acc when is_atom(key) ->
        walk(value, acc)

      value, acc ->
        walk(value, acc)
    end)
  end

  defp walk(module, {texts, refs} = acc)
       when is_atom(module) and module not in [nil, true, false] do
    if resource?(module), do: {texts, MapSet.put(refs, module)}, else: acc
  end

  defp walk(_value, acc), do: acc

  @doc """
  The texts that an Ash expression gives as its value: a string, or the
  string branches of its `if` and `cond`. The companion translates the
  value of a content or a confirmation expression (`render expr(if done?,
  do: "Done", else: "Open")`), so these are msgids.

      iex> require Ash.Expr
      iex> PyroManiac.Gettext.expression_texts(Ash.Expr.expr(if done?, do: "Done", else: "Open"))
      ["Done", "Open"]
  """
  def expression_texts(text) when is_binary(text), do: [text]

  def expression_texts(%Ash.Query.Call{name: :if, args: [_condition, branches]})
      when is_list(branches),
      do: Enum.flat_map(Keyword.values(branches), &expression_texts/1)

  def expression_texts(%Ash.Query.Function.If{arguments: [_condition | branches]}),
    do: Enum.flat_map(branches, &expression_texts/1)

  def expression_texts(_expression), do: []

  # An entity with a `name` and no `label`: the label that the renderers
  # derive from the name.
  defp derived_label(%{name: name, label: label}, {texts, refs})
       when label in [nil, []] and is_atom(name) and name not in [nil, true, false],
       do: {[PyroManiac.Info.field_label(name) | texts], refs}

  defp derived_label(_map, acc), do: acc

  defp resource?(module) do
    String.starts_with?(Atom.to_string(module), "Elixir.") and Code.ensure_loaded?(module) and
      Ash.Resource.Info.resource?(module)
  end

  # The labels of the public fields of a resource and of their enum values.
  defp resource_texts(resource) do
    fields =
      Ash.Resource.Info.public_attributes(resource) ++
        Ash.Resource.Info.public_calculations(resource) ++
        Ash.Resource.Info.public_aggregates(resource) ++
        Ash.Resource.Info.public_relationships(resource)

    Enum.flat_map(fields, fn field ->
      enum =
        case Map.get(field, :type) do
          nil ->
            []

          type ->
            (PyroManiac.TypeInfer.closed_values(type, Map.get(field, :constraints) || []) || [])
            |> Enum.map(& &1.label)
        end

      [PyroManiac.Info.field_label(field.name) | enum]
    end) ++ notification_texts(resource) ++ version_texts(resource)
  rescue
    _ -> []
  end

  # The labels of the actions of a resource with versions (AshPaperTrail),
  # which `:pm-activity` shows ("Ana ran Advance").
  defp version_texts(resource) do
    if AshPaperTrail.Resource in Spark.extensions(resource),
      do: Map.values(PyroManiac.Template.Ash.Collab.version_actions(resource)),
      else: []
  end

  # The messages of the kinds of a notification resource.
  defp notification_texts(resource) do
    if PyroManiac.Notifications in Spark.extensions(resource),
      do: Keyword.values(PyroManiac.Notifications.kinds(resource)),
      else: []
  end
end
