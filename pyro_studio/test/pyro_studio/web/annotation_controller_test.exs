defmodule Pyro.Studio.Web.AnnotationControllerTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Fixtures

  setup do
    on_exit(fn ->
      for a <- Annotations.list(), Annotation.open?(a), do: Annotations.dismiss(a.id, "test over")
    end)

    # A session and its CSRF token, as the Studio page has them.
    conn = get(build_conn(), "/")

    [_, token] =
      Regex.run(~r/<meta name="csrf-token" content="([^"]+)"/, html_response(conn, 200))

    %{page: conn, token: token}
  end

  defp upload(png) do
    path = Path.join(System.tmp_dir!(), "pyro-ann-upload-#{System.unique_integer([:positive])}")
    File.write!(path, png)
    on_exit(fn -> File.rm(path) end)
    %Plug.Upload{path: path, filename: "annotation.png", content_type: "image/png"}
  end

  # Phoenix.ConnTest skips CSRF checks unless told otherwise.
  defp csrf_on(conn), do: put_private(conn, :plug_skip_csrf_protection, false)

  defp create(page, token, body) do
    page
    |> recycle()
    |> csrf_on()
    |> put_req_header("x-csrf-token", token)
    |> post("/annotations", body)
  end

  test "creates an annotation with its image", %{page: page, token: token} do
    png = Fixtures.png(20, 10)

    conn =
      create(page, token, %{
        "annotation" => Jason.encode!(Fixtures.annotation_params()),
        "image" => upload(png)
      })

    assert %{"id" => id, "number" => n, "status" => "pending", "image" => true} =
             json_response(conn, 201)

    assert is_integer(n)

    assert %Annotation{comment: "Make the corners rounder.", image: %{"width" => 20}} =
             Annotations.get(id)

    assert {:ok, ^png} = Annotations.image(id)
  end

  test "an annotation without an image is fine", %{page: page, token: token} do
    conn = create(page, token, %{"annotation" => Jason.encode!(Fixtures.annotation_params())})
    assert %{"image" => false, "delivery" => delivery} = json_response(conn, 201)
    # The tests configure no agent, so nothing is delivered.
    assert delivery == nil
  end

  test "needs the page's CSRF token", %{page: page} do
    body = %{"annotation" => Jason.encode!(Fixtures.annotation_params())}

    assert_error_sent 403, fn -> create(page, "forged", body) end
    assert_error_sent 403, fn -> post(csrf_on(build_conn()), "/annotations", body) end
  end

  test "refuses bad payloads", %{page: page, token: token} do
    assert %{"error" => "annotation is missing"} = create(page, token, %{}) |> json_response(400)

    assert %{"error" => "annotation is not a JSON object"} =
             create(page, token, %{"annotation" => "[1"}) |> json_response(400)

    assert %{"error" => "comment is missing"} =
             create(page, token, %{
               "annotation" => Jason.encode!(Fixtures.annotation_params(%{"comment" => ""}))
             })
             |> json_response(400)

    assert %{"error" => "story not found"} =
             create(page, token, %{
               "annotation" => Jason.encode!(Fixtures.annotation_params(%{"story" => "nope"}))
             })
             |> json_response(400)

    json = Jason.encode!(Fixtures.annotation_params())

    assert %{"error" => "image is not a PNG"} =
             create(page, token, %{"annotation" => json, "image" => upload("GIF89a")})
             |> json_response(415)

    assert %{"error" => "image must be a file"} =
             create(page, token, %{"annotation" => json, "image" => "x"}) |> json_response(400)

    huge = Jason.encode!(Fixtures.annotation_params(%{"pad" => String.duplicate("x", 70_000)}))

    assert %{"error" => "annotation is larger than 64 KB"} =
             create(page, token, %{"annotation" => huge}) |> json_response(413)
  end

  test "limits the image size", %{page: page, token: token} do
    # The test limit is 50 KB; random pixels do not compress.
    noise = Fixtures.png(1, 1) <> :crypto.strong_rand_bytes(60_000)

    conn =
      create(page, token, %{
        "annotation" => Jason.encode!(Fixtures.annotation_params()),
        "image" => upload(noise)
      })

    assert %{"error" => "image is larger than 50000 bytes"} = json_response(conn, 413)
  end
end
