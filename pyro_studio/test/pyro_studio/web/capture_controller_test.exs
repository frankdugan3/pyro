defmodule Pyro.Studio.Web.CaptureControllerTest do
  use Pyro.Studio.ConnCase, async: false

  alias Pyro.Studio.Capture
  alias Pyro.Studio.Fixtures

  # The test process is the capture agent.
  setup do
    :ok = Capture.register_agent(self())
    :ok = Capture.update_agent(self(), "on", %{})
    :ok
  end

  defp start_request(kind) do
    task = Task.async(fn -> Capture.request(kind, %{cell: "default"}, timeout: 1_000) end)
    assert_receive {:pyro_capture_request, request}
    {task, request}
  end

  defp upload(request, body, type, headers \\ []) do
    conn =
      build_conn()
      |> put_req_header("content-type", type)
      |> put_req_header("x-pyro-capture-token", request["token"])

    headers
    |> Enum.reduce(conn, fn {k, v}, conn -> put_req_header(conn, k, v) end)
    |> post(request["upload"], body)
  end

  test "a PNG upload resolves the waiting screenshot with its metadata" do
    {task, request} = start_request(:screenshot)
    png = Fixtures.png(20, 10)
    meta = URI.encode(~s({"crop":"element","dpr":2,"note":"ü"}), &URI.char_unreserved?/1)

    conn = upload(request, png, "image/png", [{"x-pyro-capture-meta", meta}])
    assert conn.status == 204

    assert {:ok, %{png: ^png, width: 20, height: 10, meta: meta}} = Task.await(task)
    assert meta == %{"crop" => "element", "dpr" => 2, "note" => "ü"}
  end

  test "a JSON snapshot upload resolves the waiting snapshot" do
    {task, request} = start_request(:snapshot)
    conn = upload(request, Jason.encode!(%{snapshot: %{tag: "pyro-button"}}), "application/json")
    assert conn.status == 204
    assert Task.await(task) == {:ok, %{"tag" => "pyro-button"}}
  end

  test "a JSON error upload fails the request with the browser's message" do
    {task, request} = start_request(:screenshot)
    conn = upload(request, Jason.encode!(%{error: "part not found"}), "application/json")
    assert conn.status == 204
    assert Task.await(task) == {:error, {:capture_failed, "part not found"}}
  end

  test "a wrong token is refused and the request stays pending" do
    {task, request} = start_request(:screenshot)
    conn = upload(%{request | "token" => "forged"}, Fixtures.png(2, 2), "image/png")
    assert response(conn, 403) =~ "wrong capture token"
    assert request["id"] in Capture.pending()

    assert upload(request, Fixtures.png(2, 2), "image/png").status == 204
    assert {:ok, _} = Task.await(task)
  end

  test "an unknown id is 404" do
    conn =
      build_conn()
      |> put_req_header("content-type", "image/png")
      |> put_req_header("x-pyro-capture-token", "x")
      |> post("/capture/nope", Fixtures.png(2, 2))

    assert response(conn, 404) =~ "unknown capture request"
  end

  test "uploads above the size limit are 413" do
    {task, request} = start_request(:screenshot)
    big = Fixtures.png(1, 1) <> :binary.copy("x", Capture.max_bytes() + 10)
    assert response(upload(request, big, "image/png"), 413) =~ "larger than"
    assert request["id"] in Capture.pending()
    assert upload(request, Fixtures.png(2, 2), "image/png").status == 204
    assert {:ok, _} = Task.await(task)
  end

  test "a second upload is 409" do
    {task, request} = start_request(:screenshot)
    assert upload(request, Fixtures.png(2, 2), "image/png").status == 204
    assert {:ok, _} = Task.await(task)
    assert response(upload(request, Fixtures.png(2, 2), "image/png"), 409) =~ "no longer pending"
  end

  test "a body that does not fit the request kind is 415" do
    {task, request} = start_request(:snapshot)
    assert upload(request, Fixtures.png(2, 2), "image/png").status == 415
    assert upload(request, "not a png", "text/plain").status == 415
    assert upload(request, Jason.encode!(%{other: 1}), "application/json").status == 415

    assert upload(request, Jason.encode!(%{snapshot: %{}}), "application/json").status == 204
    assert {:ok, %{}} = Task.await(task)

    {task, request} = start_request(:screenshot)
    assert upload(request, "GIF89a not png", "image/png").status == 415
    assert upload(request, Fixtures.png(2, 2), "image/png").status == 204
    assert {:ok, _} = Task.await(task)
  end
end
