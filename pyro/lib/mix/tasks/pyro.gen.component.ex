if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Pyro.Gen.Component do
    @shortdoc "Creates a Pyro component and adds it to the library"
    @moduledoc """
    #{@shortdoc}.

        mix pyro.gen.component MyApp.Components.Card
        mix pyro.gen.component MyApp.Components.Card --description "A box for related content."
        mix pyro.gen.component MyApp.Components.Toolbar --from MyApp.Components.Card

    The task writes a component module that compiles and passes every check:
    a `~PYRO` template that renders the default slot, a `:host` style, the
    docs and a default story. It then adds the module to `components:` in
    the library from the project config, `pyro: [library: ...]`.

    ## Options

      * `--name` - the component name. Defaults to the last part of the module, in snake_case.
      * `--description` - the one-line summary.
      * `--guide` - guidance on when to use the component.
      * `--from MODULE` - copy an existing component instead of the blank template.
      * `--library MODULE` - the library to add the component to.
      * `--yes` - write the changes without asking.
    """

    use Igniter.Mix.Task

    alias Igniter.Code.Function, as: CodeFunction

    @impl Igniter.Mix.Task
    def info(_argv, _parent) do
      %Igniter.Mix.Task.Info{
        group: :pyro,
        positional: [:module],
        schema: [
          name: :string,
          description: :string,
          guide: :string,
          from: :string,
          library: :string,
          yes: :boolean
        ],
        aliases: [y: :yes]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      module = Igniter.Project.Module.parse(igniter.args.positional.module)
      opts = igniter.args.options
      name = opts[:name] || default_name(module)

      with :ok <- check_name(name),
           {:ok, library} <- library(opts),
           {:ok, contents} <- contents(name, library, opts) do
        if Igniter.Project.Module.module_exists(igniter, module) |> elem(0) do
          Igniter.add_issue(igniter, "#{inspect(module)} already exists.")
        else
          igniter
          |> Igniter.Project.Module.create_module(module, contents)
          |> add_to_library(library, module)
        end
      else
        {:error, message} -> Igniter.add_issue(igniter, message)
      end
    end

    defp default_name(module), do: module |> Module.split() |> List.last() |> Macro.underscore()

    defp check_name(name) do
      if Regex.match?(~r/^[a-z][a-z0-9]*(_[a-z0-9]+)*$/, name),
        do: :ok,
        else:
          {:error,
           "The name #{inspect(name)} is not snake_case, such as `card` or `date_picker`."}
    end

    defp library(opts) do
      case opts[:library] || get_in(Mix.Project.config(), [:pyro, :library]) do
        nil ->
          {:error, "Set `pyro: [library: MyLibrary]` in the project config, or pass `--library`."}

        library when is_binary(library) ->
          {:ok, Module.concat([library])}

        library ->
          {:ok, library}
      end
    end

    # The design file comes from the compiled library.
    defp design(library) do
      Mix.Task.run("compile", [])

      case Code.ensure_loaded(library) do
        {:module, _} -> {:ok, Pyro.Library.Info.design(library)}
        _ -> {:error, "The library #{inspect(library)} does not compile."}
      end
    end

    defp contents(name, library, opts) do
      case opts[:from] do
        nil -> blank(name, library, opts)
        from -> copy(Module.concat([from]), name)
      end
    end

    defp blank(name, library, opts) do
      with {:ok, design} <- design(library) do
        description = opts[:description] || "A #{String.replace(name, "_", " ")} component."

        guide =
          opts[:guide] || "Describe when to use this component, and when to use another one."

        {:ok,
         """
         @moduledoc #{inspect(description)}
         use Pyro.Component, design: #{inspect(design)}

         component :#{name} do
           description #{inspect(description)}

           guide \"\"\"
           #{guide}
           \"\"\"

           slot :inner_block, doc: "The content."

           template ~PYRO\"\"\"
           <div><:slot /></div>
           \"\"\"

           style ~CSS\"\"\"
           :host {
             display: block;
           }
           \"\"\"

           stories do
             story :default do
               slots inner_block: "Content"
               root tag: :div
             end
           end
         end
         """}
      end
    end

    # Copies the body of an existing component and renames it.
    defp copy(from, name) do
      Mix.Task.run("compile", [])

      with {:module, _} <- Code.ensure_loaded(from),
           true <- Pyro.Component.component?(from),
           source when is_list(source) <- from.module_info(:compile)[:source],
           {:ok, text} <- File.read(to_string(source)),
           {:ok, {:defmodule, _, _}} <- Code.string_to_quoted(text),
           [_, body] <-
             Regex.run(
               ~r/\Adefmodule\s+#{Regex.escape(inspect(from))}\s+do\n(.*)\nend\s*\z/s,
               text
             ) do
        old = Pyro.Component.Info.ir(from).name

        body =
          Regex.replace(~r/^(\s*)component :#{old} do$/m, body, "\\1component :#{name} do",
            global: false
          )

        {:ok,
         body |> String.split("\n") |> Enum.map_join("\n", &String.replace_prefix(&1, "  ", ""))}
      else
        _ ->
          {:error,
           "#{inspect(from)} is not a Pyro component with one module in its file, so it cannot be copied."}
      end
    end

    defp add_to_library(igniter, library, module) do
      Igniter.Project.Module.find_and_update_module!(
        igniter,
        library,
        &add_to_components(&1, library, module)
      )
    end

    defp add_to_components(zipper, library, module) do
      with {:ok, zipper} <-
             CodeFunction.move_to_function_call_in_current_scope(zipper, :use, 2),
           {:ok, zipper} <- CodeFunction.move_to_nth_argument(zipper, 1) do
        Igniter.Code.Keyword.put_in_keyword(
          zipper,
          [:components],
          [module],
          &Igniter.Code.List.append_new_to_list(&1, module)
        )
      else
        _ ->
          {:error,
           "#{inspect(library)} has no `use Pyro.Library, components: [...]` to add the component to."}
      end
    end
  end
else
  defmodule Mix.Tasks.Pyro.Gen.Component do
    @shortdoc "Creates a Pyro component and adds it to the library"
    @moduledoc "#{@shortdoc}. It needs the `igniter` package."
    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.raise("""
      mix pyro.gen.component needs igniter. Add it to the project:

          {:igniter, "~> 0.8", only: [:dev, :test]}
      """)
    end
  end
end
