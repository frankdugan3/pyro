defmodule Pyro.Studio.Web.AnnotationController do
  @moduledoc """
  Creates annotations from the Studio page: `POST /annotations`.

  The route runs with the session and CSRF protection, so only the Studio page
  can post: it sends the page's CSRF token in the `x-csrf-token` header.
  The body is `multipart/form-data` with

    * `annotation` - the JSON from the preview and the page (see
      `Pyro.Studio.Annotation.new/2`), at most 64 KB.
    * `image` - optional, the PNG crop, at most `:annotation_max_bytes`.

  Replies `201` with `{id, number, status, delivery}`, `400` for a bad payload,
  `413` for a large image and `415` for an image that is not a PNG.
  """

  use Pyro.Studio.Web, :controller

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Capture

  @max_json 64_000

  def create(conn, params) do
    with {:ok, data} <- decode(params["annotation"]),
         {:ok, png} <- image(params["image"]),
         {:ok, %Annotation{} = a} <- Annotations.create(data, png) do
      conn
      |> put_status(201)
      |> json(%{
        id: a.id,
        number: a.number,
        status: a.status,
        delivery: a.delivery,
        image: not is_nil(a.image)
      })
    else
      {:error, status, message} -> reply(conn, status, message)
      {:error, message} when is_binary(message) -> reply(conn, 400, message)
      {:error, other} -> reply(conn, 400, inspect(other))
    end
  end

  defp decode(json) when is_binary(json) and byte_size(json) <= @max_json do
    case Jason.decode(json) do
      {:ok, %{} = data} -> {:ok, data}
      _ -> {:error, 400, "annotation is not a JSON object"}
    end
  end

  defp decode(json) when is_binary(json), do: {:error, 413, "annotation is larger than 64 KB"}
  defp decode(_), do: {:error, 400, "annotation is missing"}

  defp image(nil), do: {:ok, nil}

  defp image(%Plug.Upload{path: path}) do
    max = Application.get_env(:pyro_studio, :annotation_max_bytes, 5_000_000)

    with {:ok, %{size: size}} <- File.stat(path),
         true <- size <= max || {:error, 413, "image is larger than #{max} bytes"},
         {:ok, png} <- File.read(path),
         true <- Capture.png?(png) || {:error, 415, "image is not a PNG"} do
      {:ok, png}
    else
      {:error, _, _} = error -> error
      _ -> {:error, 400, "image cannot be read"}
    end
  end

  defp image(_), do: {:error, 400, "image must be a file"}

  defp reply(conn, status, message) do
    conn
    |> put_status(status)
    |> json(%{error: message})
  end
end
