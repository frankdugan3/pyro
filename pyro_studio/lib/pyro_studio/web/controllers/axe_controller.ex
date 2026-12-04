defmodule Pyro.Studio.Web.AxeController do
  @moduledoc """
  Serves axe-core at `GET /vendor/axe-core/axe.min.js`.

  The capture stage loads the script into a preview frame only while an
  `a11y_audit` runs. `Pyro.Studio.Axe.ensure/0` fetches the pinned version
  when it is not on disk. When it cannot, the reply is `404` with a message
  that says what to do.
  """

  use Pyro.Studio.Web, :controller

  alias Pyro.Studio.Axe

  def show(conn, _params) do
    case Axe.ensure() do
      {:ok, path} ->
        conn
        |> put_resp_content_type("text/javascript")
        |> put_resp_header("cache-control", "private, max-age=86400")
        |> send_file(200, path)

      {:error, message} ->
        conn
        |> put_resp_content_type("text/plain")
        |> send_resp(404, message)
    end
  end
end
