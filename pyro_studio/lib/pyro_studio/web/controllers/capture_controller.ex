defmodule Pyro.Studio.Web.CaptureController do
  @moduledoc """
  Receives capture uploads from the Studio page: `POST /capture/:id`.

  The request must carry the one-time token in the `x-pyro-capture-token` header.
  The body is one of:

    * `image/png` - the screenshot. The `x-pyro-capture-meta` header may carry
      URI-encoded JSON with details such as the crop method and device pixel ratio.
    * `application/json` with `{"snapshot": {...}}` - the snapshot.
    * `application/json` with `{"a11y": {...}}` - the accessibility audit.
    * `application/json` with `{"error": "message"}` - the browser could not capture.

  Replies `204` on success, `403` for a wrong token, `404` for an unknown id,
  `409` when the request is no longer pending, `413` above `:capture_max_bytes`
  and `415` for a body that does not fit the request kind.
  """

  use Pyro.Studio.Web, :controller

  alias Pyro.Studio.Capture

  def upload(conn, %{"id" => id}) do
    token = conn |> get_req_header("x-pyro-capture-token") |> List.first()

    with {:ok, kind} <- Capture.check(id, token),
         :ok <- check_length(conn),
         {:ok, payload, conn} <- read_payload(conn, kind),
         :ok <- Capture.resolve(id, token, payload) do
      send_resp(conn, 204, "")
    else
      {:error, reason} -> reply_error(conn, reason)
    end
  end

  defp check_length(conn) do
    case conn |> get_req_header("content-length") |> List.first() do
      nil ->
        :ok

      value ->
        check_declared_length(Integer.parse(value))
    end
  end

  defp check_declared_length({n, ""}) when n > 0,
    do: if(n > Capture.max_bytes(), do: {:error, :too_large}, else: :ok)

  defp check_declared_length(_parsed), do: :ok

  defp read_payload(conn, kind) do
    case content_type(conn) do
      "image/png" when kind == :screenshot ->
        read_png(conn)

      "application/json" ->
        json_payload(conn, kind)

      _ ->
        {:error, :unsupported_type}
    end
  end

  defp read_png(conn) do
    case read_body(conn, length: Capture.max_bytes(), read_length: 1_000_000) do
      {:ok, body, conn} ->
        if Capture.png?(body),
          do: {:ok, {:png, body, meta(conn)}, conn},
          else: {:error, :unsupported_type}

      {:more, _partial, _conn} ->
        {:error, :too_large}

      {:error, _} ->
        {:error, :unsupported_type}
    end
  end

  defp json_payload(conn, kind) do
    case conn.body_params do
      %{"error" => message} when is_binary(message) ->
        {:ok, {:error, String.slice(message, 0, 2_000)}, conn}

      %{"snapshot" => %{} = snapshot} when kind == :snapshot ->
        {:ok, {:json, snapshot}, conn}

      %{"a11y" => %{} = audit} when kind == :a11y ->
        {:ok, {:json, audit}, conn}

      _ ->
        {:error, :unsupported_type}
    end
  end

  defp content_type(conn) do
    case conn |> get_req_header("content-type") |> List.first() do
      nil -> nil
      value -> value |> String.split(";") |> hd() |> String.trim() |> String.downcase()
    end
  end

  defp meta(conn) do
    with [value | _] <- get_req_header(conn, "x-pyro-capture-meta"),
         {:ok, %{} = map} <- value |> URI.decode() |> Jason.decode() do
      map
    else
      _ -> %{}
    end
  rescue
    ArgumentError -> %{}
  end

  defp reply_error(conn, reason) do
    {status, message} =
      case reason do
        :not_found -> {404, "unknown capture request"}
        :forbidden -> {403, "wrong capture token"}
        :not_pending -> {409, "capture request is no longer pending"}
        :too_large -> {413, "upload is larger than #{Capture.max_bytes()} bytes"}
        :unsupported_type -> {415, "upload does not match the request"}
        other -> {422, inspect(other)}
      end

    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(status, message)
  end
end
