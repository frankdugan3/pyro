defmodule PyroManiac.Resource.Verifiers.VerifyExportFiles do
  @moduledoc false

  # `export_files` names a resource with `PyroManiac.Exports`, and the
  # resource exposes a read with `export? true`.

  use Spark.Dsl.Verifier

  alias PyroManiac.Resource.Expose
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    case Verifier.get_option(dsl, [:pyro_maniac], :export_files) do
      nil -> :ok
      files -> verify_files(dsl, files)
    end
  end

  defp verify_files(dsl, files) do
    module = Verifier.get_persisted(dsl, :module)

    cond do
      not Enum.any?(
        Verifier.get_entities(dsl, [:pyro_maniac]),
        &match?(%Expose{export?: true}, &1)
      ) ->
        error(
          module,
          dsl,
          "export_files names where full exports are stored, but no read is exposed with `export? true`: add it to the `expose` of a read, or remove `export_files`"
        )

      not export_files?(files) ->
        error(
          module,
          dsl,
          "export_files #{inspect(files)} is not a resource with `PyroManiac.Exports`: add the extension to it, or name the export file resource"
        )

      true ->
        :ok
    end
  end

  defp export_files?(files) do
    match?({:module, _}, Code.ensure_compiled(files)) and Ash.Resource.Info.resource?(files) and
      PyroManiac.Exports in Spark.extensions(files)
  end

  defp error(module, dsl, message) do
    {:error,
     Spark.Error.DslError.exception(
       module: module,
       path: [:pyro_maniac, :export_files],
       location: Spark.Dsl.Extension.get_opt_anno(dsl, [:pyro_maniac], :export_files),
       message: message
     )}
  end
end
