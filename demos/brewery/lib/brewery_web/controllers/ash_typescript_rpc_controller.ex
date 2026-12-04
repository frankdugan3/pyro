defmodule BreweryWeb.AshTypescriptRpcController do
  use BreweryWeb, :controller

  # AshTypescript's RPC, with ash_localize's units and translated errors
  # (`PyroManiac.Solid.Rpc`).
  def run(conn, params) do
    result = PyroManiac.Solid.Rpc.run_action(:brewery, conn, params)
    json(conn, result)
  end

  def validate(conn, params) do
    result = PyroManiac.Solid.Rpc.validate_action(:brewery, conn, params)
    json(conn, result)
  end
end
