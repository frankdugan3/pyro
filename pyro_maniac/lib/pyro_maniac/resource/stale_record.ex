if Code.ensure_loaded?(AshTypescript.Rpc.Error) do
  defimpl AshTypescript.Rpc.Error, for: Ash.Error.Changes.StaleRecord do
    # Ash's `optimistic_lock` (and a record changed or gone under an update):
    # the RPC error `stale_record`, an edit conflict to pyro-maniac-solid.
    def to_error(error) do
      %{
        message: "was changed by someone else since it was shown",
        short_message: "Stale record",
        vars: %{},
        type: "stale_record",
        fields: List.wrap(error.field),
        path: Map.get(error, :path) || []
      }
    end
  end
end
