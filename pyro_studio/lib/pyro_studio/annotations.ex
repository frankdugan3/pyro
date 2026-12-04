defmodule Pyro.Studio.Annotations do
  @moduledoc """
  The annotation store. It owns every `Pyro.Studio.Annotation`, persists them
  with `Pyro.Studio.Annotations.Files` and sends each new one to the agent.

  Delivery goes through `Pyro.Studio.Agent`: `create/2` calls
  `Pyro.Studio.Agent.ask/3` with kind `:annotate`. The request waits until
  the agent takes it; the annotation shows `delivery: "queued"` until then.
  The agent's answer arrives as a cast when its prompt ends and maps onto the
  thread and status (see `Pyro.Studio.Annotation.apply_reply/2`).

  Subscribers of `subscribe/0` get `{:annotation, annotation}` on every change.

  Config: `:annotations_path` (the directory), `:annotations_retention_days`
  (closed annotations older than this are deleted, default 7) and
  `:annotations_max_closed` (default 200).
  """

  use GenServer

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations.Files
  alias Pyro.Studio.Agent
  alias Pyro.Studio.Library

  @topic "annotations"
  @prune_every :timer.hours(1)

  # Client --------------------------------------------------------------------

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Subscribes the caller to `{:annotation, annotation}` messages."
  def subscribe, do: Phoenix.PubSub.subscribe(Pyro.Studio.PubSub, @topic)

  @doc """
  Lists annotations, newest first. Options: `:component` (name, tag or module)
  and `:status` (an atom or string).
  """
  def list(opts \\ []), do: GenServer.call(__MODULE__, {:list, opts})

  @doc "Fetches one annotation, or `nil`."
  def get(id), do: GenServer.call(__MODULE__, {:get, id})

  @doc "Reads the annotation's PNG: `{:ok, png}` or `:error`."
  def image(id) do
    case get(id) do
      %Annotation{image: %{}} -> Files.read_image(dir(), id)
      _ -> :error
    end
  end

  @doc """
  Creates an annotation from the page's JSON and an optional PNG, saves it and
  sends it to Claude. Returns `{:ok, annotation}` or `{:error, message}`.
  """
  def create(params, png \\ nil) do
    with {:ok, a} <- Annotation.new(params, Library.stories()) do
      GenServer.call(__MODULE__, {:create, a, png})
    end
  end

  @doc "Resolves an open annotation with a summary of what changed."
  def resolve(id, summary, by \\ :agent),
    do: GenServer.call(__MODULE__, {:close, id, :resolve, summary, by})

  @doc "Dismisses an open annotation with a reason."
  def dismiss(id, reason, by \\ :developer),
    do: GenServer.call(__MODULE__, {:close, id, :dismiss, reason, by})

  @doc "Reopens a resolved or dismissed annotation and sends it to Claude again."
  def reopen(id), do: GenServer.call(__MODULE__, {:reopen, id})

  @doc """
  Deletes the resolved and dismissed annotations of a component (by name),
  with their files. Subscribers get `{:annotations_cleared, component}`.
  Returns `{:ok, count}`.
  """
  def clear_closed(component), do: GenServer.call(__MODULE__, {:clear_closed, component})

  @doc false
  # Called by `Pyro.Studio.Agent` (as a cast, so the two servers never wait on each other).
  def agent_reply(annotation_id, reply),
    do: GenServer.cast(__MODULE__, {:agent_reply, annotation_id, reply})

  @doc false
  def agent_delivered(annotation_id, request_id),
    do: GenServer.cast(__MODULE__, {:agent_delivered, annotation_id, request_id})

  @doc "The configured annotations directory."
  def dir do
    Application.get_env(:pyro_studio, :annotations_path) ||
      Path.expand("_build/pyro_annotations", File.cwd!())
  end

  # Server --------------------------------------------------------------------

  @impl true
  def init(opts) do
    dir = Keyword.get(opts, :path, dir())
    loaded = Files.load(dir)
    kept = prune(dir, loaded)
    by_id = Map.new(kept, &{&1.id, &1})
    next = Enum.reduce(kept, 0, &max(&1.number || 0, &2)) + 1
    Process.send_after(self(), :prune, @prune_every)
    {:ok, %{dir: dir, by_id: by_id, next: next}, {:continue, :resume}}
  end

  # After a restart: undelivered annotations go to the agent again. A delivered
  # one keeps its thread; the agent's session did not survive the restart.
  @impl true
  def handle_continue(:resume, s) do
    s =
      s.by_id
      |> Map.values()
      |> Enum.filter(&Annotation.open?/1)
      |> Enum.sort_by(& &1.number)
      |> Enum.reduce(s, fn a, s ->
        if a.delivery == "sent" and a.request_id do
          s
        else
          put(s, deliver(a, Annotation.summary(a)))
        end
      end)

    {:noreply, s}
  end

  @impl true
  def handle_call({:list, opts}, _from, s), do: {:reply, filter(s, opts), s}
  def handle_call({:get, id}, _from, s), do: {:reply, s.by_id[id], s}

  def handle_call({:create, a, png}, _from, s) do
    id = "ann_" <> (9 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false))
    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    a = %{a | id: id, number: s.next, inserted_at: now, updated_at: now}

    a =
      if is_binary(png) do
        :ok = Files.save_image(s.dir, id, png)
        %{a | image: png_info(png)}
      else
        a
      end

    a = deliver(a, Annotation.summary(a))
    s = %{put(s, a) | next: s.next + 1}
    {:reply, {:ok, a}, s}
  end

  def handle_call({:close, id, event, text, by}, _from, s) do
    with %Annotation{} = a <- s.by_id[id] || {:error, :not_found},
         {:ok, closed} <- Annotation.transition(a, event, by) do
      closed = Annotation.add_message(closed, role(by), message(event, text))
      if a.delivery == "queued" and a.request_id, do: safe(fn -> Agent.cancel(a.request_id) end)
      closed = if closed.delivery == "queued", do: %{closed | delivery: nil}, else: closed
      {:reply, {:ok, closed}, put(s, closed)}
    else
      {:error, reason} -> {:reply, {:error, reason}, s}
    end
  end

  def handle_call({:clear_closed, component}, _from, s) do
    {cleared, kept} =
      s.by_id
      |> Map.values()
      |> Enum.split_with(&(&1.component == component and not Annotation.open?(&1)))

    Enum.each(cleared, &Files.delete(s.dir, &1.id))

    if cleared != [],
      do: Phoenix.PubSub.broadcast(Pyro.Studio.PubSub, @topic, {:annotations_cleared, component})

    {:reply, {:ok, length(cleared)}, %{s | by_id: Map.new(kept, &{&1.id, &1})}}
  end

  def handle_call({:reopen, id}, _from, s) do
    with %Annotation{} = a <- s.by_id[id] || {:error, :not_found},
         {:ok, a} <- Annotation.transition(a, :reopen) do
      a = Annotation.add_message(a, "developer", "Reopened.")
      a = deliver(a, "The developer reopened this annotation.\n\n" <> Annotation.summary(a))
      {:reply, {:ok, a}, put(s, a)}
    else
      {:error, reason} -> {:reply, {:error, reason}, s}
    end
  end

  @impl true
  def handle_cast({:agent_reply, id, reply}, s) do
    case s.by_id[id] do
      %Annotation{} = a -> {:noreply, put(s, Annotation.apply_reply(a, reply))}
      nil -> {:noreply, s}
    end
  end

  def handle_cast({:agent_delivered, id, request_id}, s) do
    case s.by_id[id] do
      %Annotation{request_id: ^request_id} = a -> {:noreply, put(s, %{a | delivery: "sent"})}
      _ -> {:noreply, s}
    end
  end

  @impl true
  def handle_info(:prune, s) do
    Process.send_after(self(), :prune, @prune_every)
    kept = prune(s.dir, Map.values(s.by_id))
    {:noreply, %{s | by_id: Map.new(kept, &{&1.id, &1})}}
  end

  def handle_info(_msg, s), do: {:noreply, s}

  # Helpers -------------------------------------------------------------------

  defp put(s, a) do
    :ok = Files.save(s.dir, a)
    Phoenix.PubSub.broadcast(Pyro.Studio.PubSub, @topic, {:annotation, a})
    %{s | by_id: Map.put(s.by_id, a.id, a)}
  end

  defp deliver(a, text) do
    opts = [
      component: a.module,
      file: a.file,
      annotation_id: a.id,
      meta: %{annotation_id: a.id, story: a.story, cell: a.cell}
    ]

    if a.delivery == "queued" and a.request_id, do: safe(fn -> Agent.cancel(a.request_id) end)

    case safe(fn -> Agent.ask(:annotate, text, opts) end) do
      {:ok, rid} -> %{a | request_id: rid, delivery: "queued"}
      _ -> %{a | delivery: nil}
    end
  end

  # The agent server may be down (it restarts on its own); the annotation stays saved.
  defp safe(fun) do
    fun.()
  catch
    :exit, _ -> {:error, :agent_down}
  end

  defp filter(s, opts) do
    component =
      case opts[:component] do
        nil -> nil
        key -> (Library.component(Library.stories(), to_string(key)) || %{"name" => key})["name"]
      end

    status = opts[:status] && to_string(opts[:status])

    s.by_id
    |> Map.values()
    |> Enum.filter(
      &((is_nil(component) or &1.component == component) and
          (is_nil(status) or Atom.to_string(&1.status) == status))
    )
    |> Enum.sort_by(& &1.number, :desc)
  end

  defp prune(dir, annotations) do
    days = Application.get_env(:pyro_studio, :annotations_retention_days, 7)
    max_closed = Application.get_env(:pyro_studio, :annotations_max_closed, 200)
    Files.prune(dir, annotations, DateTime.utc_now(), days * 86_400, max_closed)
  end

  defp role(:agent), do: "agent"
  defp role(_), do: "developer"

  defp message(:resolve, text), do: "Resolved: " <> to_string(text)
  defp message(:dismiss, text), do: "Dismissed: " <> to_string(text)

  defp png_info(
         <<137, 80, 78, 71, 13, 10, 26, 10, _::32, "IHDR", w::32, h::32, _::binary>> = png
       ),
       do: %{"width" => w, "height" => h, "bytes" => byte_size(png)}

  defp png_info(png), do: %{"bytes" => byte_size(png)}
end
