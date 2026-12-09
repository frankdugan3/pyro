defmodule Brewery.Production.BatchVersionMixin do
  @moduledoc """
  What the version resource of a batch (`Brewery.Production.Batch.Version`,
  AshPaperTrail) adds: the surface that a batch's activity reads
  through RPC (`:pm-activity`), and its TypeScript name.
  """

  @doc false
  def mixin do
    quote do
      # A batch's versions go with it (no version is made on a destroy).
      postgres do
        references do
          reference :version_source, on_delete: :delete
        end
      end

      pyro_maniac do
        default_label :version_action_name

        expose :read do
          loads [:*, :user]
          filter [:*]
          sort [:*]
        end
      end

      typescript do
        type_name "BatchVersion"
      end

      resource do
        description "A change of a batch: who, which action, what changed."
        plural_name :batch_versions
        short_name :batch_version
      end
    end
  end
end
