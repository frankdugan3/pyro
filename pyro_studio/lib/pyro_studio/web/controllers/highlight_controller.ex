defmodule Pyro.Studio.Web.HighlightController do
  @moduledoc """
  Serves the stylesheet of the code tabs' syntax highlighting at
  `GET /highlight.css` (`Pyro.Studio.Highlight.css/0`).
  """

  use Pyro.Studio.Web, :controller

  alias Pyro.Studio.Highlight

  def show(conn, _params) do
    conn
    |> put_resp_content_type("text/css")
    |> put_resp_header("cache-control", "private, max-age=86400")
    |> send_resp(200, Highlight.css())
  end
end
