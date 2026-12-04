if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Pyro.Remove.Component do
    @shortdoc "Removes a Pyro component and takes it out of the library"
    @moduledoc """
    #{@shortdoc}.

        mix pyro.remove.component MyApp.Components.Card

    The task deletes the file of the component and its controller file, when
    no other component uses it. It also removes the module from
    `components:` in the library from the project config, `pyro: [library: ...]`.

    It refuses when another component nests this one, because that component
    would no longer compile, and when the file defines other modules too.
    Run `mix pyro.gen` afterwards; it removes the generated files that no
    emitter writes any more.

    ## Options

      * `--library MODULE` - the library to remove the component from.
      * `--yes` - write the changes without asking.
    """

    use Igniter.Mix.Task

    alias Igniter.Code.Common
    alias Igniter.Code.Function, as: CodeFunction

    @impl Igniter.Mix.Task
    def info(_argv, _parent) do
      %Igniter.Mix.Task.Info{
        group: :pyro,
        positional: [:module],
        schema: [library: :string, yes: :boolean],
        aliases: [y: :yes]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      module = Igniter.Project.Module.parse(igniter.args.positional.module)

      with {:ok, library} <- library(igniter.args.options),
           :ok <- check_dependents(library, module),
           {:ok, igniter, path} <- file(igniter, module) do
        igniter
        |> Igniter.rm(path)
        |> remove_controller(library, module, path)
        |> remove_from_library(library, module)
      else
        {:error, message} -> Igniter.add_issue(igniter, message)
        {:error, message, igniter} -> Igniter.add_issue(igniter, message)
      end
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

    # A component that nests the removed one would no longer compile.
    defp check_dependents(library, module) do
      Mix.Task.run("compile", [])

      case Code.ensure_loaded(library) do
        {:module, _} -> check_nested_in(library, module)
        _ -> {:error, "The library #{inspect(library)} does not compile."}
      end
    end

    defp check_nested_in(library, module) do
      dependents =
        for other <- Pyro.Library.Info.components(library),
            other != module,
            Pyro.Component.component?(other),
            module in Pyro.Component.Info.ir(other).uses_components,
            do: inspect(other)

      case dependents do
        [] ->
          :ok

        list ->
          {:error,
           "#{inspect(module)} is nested in #{Enum.join(list, ", ")}. Remove it from their templates first."}
      end
    end

    defp file(igniter, module) do
      case Igniter.Project.Module.find_module(igniter, module) do
        {:ok, {igniter, source, _zipper}} ->
          path = Rewrite.Source.get(source, :path)
          content = Rewrite.Source.get(source, :content)

          if length(Regex.scan(~r/^\s*defmodule\s/m, content)) == 1,
            do: {:ok, igniter, path},
            else:
              {:error,
               "#{path} defines other modules too. Remove #{inspect(module)} from it by hand.",
               igniter}

        {:error, igniter} ->
          {:error, "#{inspect(module)} does not exist.", igniter}
      end
    end

    # The controller file goes too, unless another component uses it.
    defp remove_controller(igniter, library, module, path) do
      ir = Pyro.Component.Info.ir(module)

      if ir.controller do
        controller = Path.join(Path.dirname(path), ir.controller.path)

        shared? =
          Pyro.Library.Info.components(library)
          |> Enum.filter(&(&1 != module and Pyro.Component.component?(&1)))
          |> Enum.map(&Pyro.Component.Info.ir/1)
          |> Enum.any?(fn other ->
            other.controller != nil and
              Path.expand(other.controller.path, Path.dirname(other.file)) ==
                Path.expand(controller)
          end)

        if shared? or not File.exists?(controller),
          do: igniter,
          else: Igniter.rm(igniter, controller)
      else
        igniter
      end
    end

    defp remove_from_library(igniter, library, module) do
      Igniter.Project.Module.find_and_update_module!(
        igniter,
        library,
        &remove_from_components(&1, module)
      )
    end

    defp remove_from_components(zipper, module) do
      with {:ok, zipper} <-
             CodeFunction.move_to_function_call_in_current_scope(zipper, :use, 2),
           {:ok, zipper} <- CodeFunction.move_to_nth_argument(zipper, 1),
           {:ok, zipper} <- Igniter.Code.Keyword.get_key(zipper, :components) do
        case Igniter.Code.List.remove_from_list(zipper, &Common.nodes_equal?(&1, module)) do
          {:ok, zipper} -> {:ok, zipper}
          :error -> {:ok, zipper}
        end
      else
        _ -> {:ok, zipper}
      end
    end
  end
else
  defmodule Mix.Tasks.Pyro.Remove.Component do
    @shortdoc "Removes a Pyro component and takes it out of the library"
    @moduledoc "#{@shortdoc}. It needs the `igniter` package."
    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.raise("""
      mix pyro.remove.component needs igniter. Add it to the project:

          {:igniter, "~> 0.8", only: [:dev, :test]}
      """)
    end
  end
end
