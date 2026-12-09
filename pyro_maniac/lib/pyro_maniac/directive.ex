defmodule PyroManiac.Directive do
  @moduledoc """
  The behaviour of a pyro_maniac directive: one module per directive
  (`PyroManiac.Directives.Read`, `PyroManiac.Directives.Run`, ...), which
  `PyroManiac.Template.Ash`, the template extension, lists and dispatches
  to.

  A directive module has:

    * `spec/0`, from the options of `use PyroManiac.Directive`:
      * `:name` - the bare name, an atom (`:read`; the template writes
        `:pm-read`, the prefix of `PyroManiac.Template.Ash`);
      * `:syntax`, `:on`, `:doc` and `:text` - as in
        `c:Pyro.Template.Extension.directives/0`;
      * `:group` - the area of the cheatsheet: `:lists`, `:actions`,
        `:pages`, `:boards`, `:dashboards` or `:collab`;
      * `:companions` - the bare names of the directives that only go
        beside this one and that its lowering reads (`[:confirm, :draft]`
        for `:run`);
      * `:host` - for a companion, the directives whose lowering reads it;
      * `:internal` - true for a directive that a check or a lowering
        adds itself (`:steps`, `:tree`, `:grouped`), which an app does not
        write;
      * `:listed` - false for an internal directive that the parser never
        sees (default true);
      * `:runtime` - the files of `pyro-maniac-solid` (`assets/src/`) that
        the Solid lowering uses;
    * `check/3` - `c:Pyro.Template.Extension.check/3` for one occurrence
      (default: the node as it is);
    * `solid/3` and `live_view/3` - the lowering for each target
      (`c:Pyro.Template.Extension.lower/4` without the target), each
      optional: `lower/4` gives `:unsupported` for a target that the module
      does not lower (LiveView, for all but `:workflow`), which is a
      compile error;
    * `bound/2` - `c:Pyro.Template.Extension.bound/2`, for a directive
      that binds a name in the whole template (default: none).

  The moduledoc of each directive says what it does, its value, where it
  goes, its companions, an example from Brewery, the errors it reports,
  the runtime that its Solid lowering uses and its LiveView status.
  """

  alias Pyro.Template.Directive

  @groups [
    lists: "Reads and lists",
    actions: "Actions and forms",
    pages: "Pages and navigation",
    boards: "Boards and time",
    dashboards: "Dashboards",
    collab: "Collaboration"
  ]

  @doc "The groups of the cheatsheet, in order, with their titles."
  def groups, do: @groups

  @callback spec() :: keyword()
  @callback check(Directive.t(), node :: struct(), env :: map()) :: term()
  @callback solid(Directive.t(), node :: struct(), ctx :: map()) :: map()
  @callback live_view(Directive.t(), node :: struct(), ctx :: map()) :: map()
  @callback bound(target :: atom(), Directive.t()) :: %{atom() => String.t()}
  @optional_callbacks solid: 3, live_view: 3

  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @behaviour PyroManiac.Directive
      @before_compile PyroManiac.Directive

      alias Pyro.Template.{Attr, Component, Directive, Element, Expr, Extension, SlotEntry, Types}

      @pm_spec Keyword.merge(
                 [
                   syntax: :expr,
                   on: [:element, :component],
                   text: false,
                   companions: [],
                   host: [],
                   internal: false,
                   listed: true,
                   runtime: []
                 ],
                 opts
               )

      @impl PyroManiac.Directive
      def spec, do: @pm_spec
    end
  end

  defmacro __before_compile__(env) do
    check =
      if !Module.defines?(env.module, {:check, 3}) do
        quote do
          @impl PyroManiac.Directive
          def check(_directive, node, _env), do: {:ok, node}
        end
      end

    bound =
      if !Module.defines?(env.module, {:bound, 2}) do
        quote do
          @impl PyroManiac.Directive
          def bound(_target, _directive), do: %{}
        end
      end

    lower =
      for target <- [:solid, :live_view] do
        if Module.defines?(env.module, {target, 3}) do
          quote do
            def lower(unquote(target), directive, node, ctx),
              do: unquote(target)(directive, node, ctx)
          end
        end
      end

    lower =
      lower ++
        [
          quote do
            @doc "Lowers the directive for a target (`PyroManiac.Directive`)."
            def lower(_target, _directive, _node, _ctx), do: :unsupported
          end
        ]

    [check, bound | lower]
  end

  @doc "The spec of a directive module as `c:Pyro.Template.Extension.directives/0` takes it."
  def extension_spec(module) do
    spec = module.spec()
    {spec[:name], Keyword.take(spec, [:syntax, :on, :doc, :text]) ++ [see: module]}
  end

  @doc """
  The example of a directive module's moduledoc: the code block after
  `**Example**`, without its indentation; nil when it has none.
  """
  def example(module) do
    with {:docs_v1, _, _, _, %{"en" => doc}, _, _} <- Code.fetch_docs(module),
         [_, after_example] <- String.split(doc, "**Example**", parts: 2),
         [_, block] <- Regex.run(~r/\n\n((?:    .*\n|\n)+)/, after_example) do
      block
      |> String.split("\n")
      |> Enum.map(&String.replace_prefix(&1, "    ", ""))
      |> Enum.join("\n")
      |> String.trim()
    else
      _ -> nil
    end
  end

  @doc """
  The cheatsheet of the directives of `PyroManiac.Template.Ash`
  (`documentation/directives.cheatmd`), grouped as `groups/0`: one card
  per directive that an app writes, with its doc, where it goes, its
  companions, its example and its module.
  """
  def cheatsheet do
    modules = PyroManiac.Template.Ash.directive_modules() ++ [PyroManiac.Directives.RunHandler]

    sections =
      Enum.map_join(@groups, "\n", fn {group, title} ->
        cards =
          for module <- modules,
              spec = module.spec(),
              spec[:group] == group and not spec[:internal],
              do: card(module, spec)

        if cards == [], do: "", else: "## #{title}\n{: .col-2}\n\n" <> Enum.join(cards, "\n")
      end)

    """
    # Directives
    <!-- Generated by `mix pyro_maniac.gen.cheatsheet` from the modules of `PyroManiac.Directives`. Do not edit. -->

    The directives of `PyroManiac.Template.Ash` in `~PYRO` templates. Each
    links to its module, which says its value, its errors and its runtime.

    #{sections}\
    """
  end

  defp card(module, spec) do
    name =
      if module == PyroManiac.Directives.RunHandler, do: "pm_run(...)", else: written(spec[:name])

    on = spec[:on] |> List.wrap() |> Enum.map_join(", ", &on_text/1)

    companions =
      case spec[:companions] do
        [] -> ""
        names -> "\nWith: #{Enum.map_join(names, ", ", &"`#{written(&1)}`")}.\n"
      end

    example =
      case example(module) do
        nil -> ""
        code -> "\n```heex\n#{code}\n```\n"
      end

    """
    ### `#{name}`

    #{spec[:doc]}

    On #{on}.
    #{companions}#{example}
    `#{inspect(module)}`
    """
  end

  defp on_text(:element), do: "an element"
  defp on_text(:component), do: "a component"
  defp on_text(:slot_entry), do: "a slot entry"
  defp on_text(other), do: to_string(other)

  @doc "A directive as the template writes it: `:pm-read` for `:read`."
  def written(name) when is_atom(name), do: ":pm-#{name}"

  @doc "An error at a directive or a node: `%{line:, column:, message:}`."
  def error(%{line: line, column: column}, message),
    do: %{line: line, column: column, message: message}

  @doc "Whether the component of a slot entry (`env.parent`) has the directive `name`."
  def parent?(env, name) do
    case env[:parent] do
      %Pyro.Template.Component{ext: ext} -> Enum.any?(ext, &(&1.name == name))
      _ -> false
    end
  end
end
