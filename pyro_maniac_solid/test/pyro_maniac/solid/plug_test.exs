defmodule PyroManiac.Solid.PlugTest do
  use ExUnit.Case, async: true

  import Plug.Test
  import Plug.Conn

  alias PyroManiac.Solid.Plug, as: SolidPlug

  @opts SolidPlug.init(
          otp_app: :pyro_maniac_solid,
          markdown_preview: {__MODULE__, :preview}
        )

  def preview(text, _scope), do: "<p>" <> text <> "</p>"

  defp post_json(path, body) do
    :post
    |> conn(path, Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> SolidPlug.call(@opts)
  end

  test "an endpoint answers JSON" do
    conn = post_json("/nav", %{"navigation" => "PyroManiac.Solid.Test.Navigation"})
    assert conn.status == 200
    assert %{"items" => ["home", "batches", "recipes", "docs"]} = Jason.decode!(conn.resp_body)
  end

  test "an error has its status" do
    conn = post_json("/chips", %{"resource" => "Nope", "action" => "read"})
    assert conn.status == 404
    assert %{"error" => _} = Jason.decode!(conn.resp_body)
  end

  test "the preview calls the option markdown_preview" do
    conn = post_json("/preview", %{"text" => "hi"})
    assert conn.status == 200
    assert Jason.decode!(conn.resp_body) == %{"html" => "<p>hi</p>"}
  end

  test "an unknown endpoint or method is not found" do
    assert post_json("/nope", %{}).status == 404
    assert post_json("/state", %{}).status == 404
    assert (:get |> conn("/can") |> SolidPlug.call(@opts)).status == 404
  end
end
