defmodule PyroManiac.Solid.Test.AshTypescriptManifest do
  @moduledoc false
  # The RPC of AshTypescript in the tests: the bulk actions run over it
  # (`PyroManiac.Bulk.Rpc`).
  use AshTypescript.Manifest, otp_app: :pyro_maniac_solid
end
