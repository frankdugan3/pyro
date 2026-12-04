if Code.ensure_loaded?(AshStorage) do
  defmodule PyroManiac.Exports.Request do
    @moduledoc """
    The change of `request` of `PyroManiac.Exports`: the export names a
    resource whose `export_files` is this resource, a read action that
    `expose` exposes with `export? true`, a format of `PyroManiac.Export`,
    and the actor may run the read; the file expires after the retention
    (`retention_days`). After the create, the resource's AshOban trigger of
    `generate` runs with the actor (a job), or without AshOban `generate`
    runs at once.
    """
    use Ash.Resource.Change

    @impl true
    def change(changeset, _opts, context) do
      days = PyroManiac.Exports.option(changeset.resource, :retention_days)
      expires_at = DateTime.add(DateTime.utc_now(), days * 86_400, :second)

      changeset
      |> Ash.Changeset.force_change_attribute(:expires_at, expires_at)
      |> validate(context)
      |> Ash.Changeset.after_action(fn _changeset, record -> schedule(record, context) end)
    end

    @impl true
    def atomic(changeset, opts, context), do: {:ok, change(changeset, opts, context)}

    defp validate(changeset, context) do
      resource = exported(Ash.Changeset.get_attribute(changeset, :resource))

      resource =
        if resource && PyroManiac.Resource.Info.export_files(resource) == changeset.resource,
          do: resource

      action = Ash.Changeset.get_attribute(changeset, :read_action)
      format = Ash.Changeset.get_attribute(changeset, :format)

      cond do
        is_nil(resource) or is_nil(exposed_read(resource, action)) ->
          Ash.Changeset.add_error(changeset,
            field: :read_action,
            message: "the export names no exposed read action"
          )

        format not in PyroManiac.Export.formats() ->
          Ash.Changeset.add_error(changeset,
            field: :format,
            message: "the format is #{Enum.join(PyroManiac.Export.formats(), " or ")}"
          )

        not can_read?(resource, exposed_read(resource, action), context) ->
          Ash.Changeset.add_error(changeset, Ash.Error.Forbidden.exception([]))

        true ->
          changeset
      end
    end

    @doc false
    # The resource of an export, by its module name, when it has
    # `PyroManiac.Resource`.
    def exported(name) when is_binary(name) do
      module = String.to_existing_atom("Elixir." <> String.trim_leading(name, "Elixir."))

      if Code.ensure_loaded?(module) and Ash.Resource.Info.resource?(module) and
           PyroManiac.Resource in Spark.extensions(module),
         do: module
    rescue
      ArgumentError -> nil
    end

    def exported(_name), do: nil

    @doc false
    # The read action of an export, by name, when `expose` exposes it with
    # `export? true`.
    def exposed_read(resource, name) when is_binary(name) do
      Enum.find_value(Ash.Resource.Info.actions(resource), fn
        %{type: :read, name: action} ->
          if Atom.to_string(action) == name and PyroManiac.Resource.Info.export?(resource, action),
            do: action

        _ ->
          nil
      end)
    end

    def exposed_read(_resource, _name), do: nil

    defp can_read?(resource, action, context) do
      Ash.can?({resource, action}, context.actor,
        tenant: context.tenant,
        maybe_is: true,
        run_queries?: false
      )
    rescue
      _ -> false
    end

    defp schedule(record, context) do
      case trigger(record.__struct__) do
        nil ->
          record
          |> Ash.Changeset.for_update(:generate, %{}, Ash.Context.to_opts(context))
          |> Ash.update()

        trigger ->
          ash_oban().run_trigger(record, trigger, actor: context.actor)
          {:ok, record}
      end
    end

    # AshOban is an optional dependency: no compile-time reference.
    defp ash_oban, do: Module.concat(["AshOban"])

    # The AshOban trigger of `generate`, when the resource has one.
    defp trigger(resource) do
      if Code.ensure_loaded?(ash_oban()) and ash_oban() in Spark.extensions(resource) do
        resource
        |> Spark.Dsl.Extension.get_entities([:oban, :triggers])
        |> Enum.find(&(&1.action == :generate))
      end
    end
  end
end
