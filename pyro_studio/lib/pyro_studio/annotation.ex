defmodule Pyro.Studio.Annotation do
  @moduledoc """
  One annotation: a comment that the developer attached to a selection in a
  story preview, with the context that Claude needs to act on it.

  The preview client collects the selection (`kind`, `rect`, `point`, `anchor`),
  the elements below it and nearby text. The Studio page adds the story context
  and the image. `new/2` validates that input, bounds its size and fills the
  component's tag, module and source file from `stories.json`.

  Status moves through guarded transitions, see `transition/3`:

      pending -> acknowledged -> resolved | dismissed
      resolved | dismissed -> pending (reopen)

  Nested client data (`rect`, `anchor`, `elements`, `thread`) stays string-keyed,
  so it round-trips through JSON unchanged.
  """

  alias Pyro.Studio.Library

  @statuses [:pending, :acknowledged, :resolved, :dismissed]
  @open [:pending, :acknowledged]
  @closed [:resolved, :dismissed]

  @transitions %{
    acknowledge: {@open, :acknowledged},
    resolve: {@open, :resolved},
    dismiss: {@open, :dismissed},
    reopen: {@closed, :pending}
  }

  @max_comment 4_000
  @max_string 500
  @max_text 1_000
  @max_elements 12
  @max_list 40
  @max_keys 48
  @max_depth 6

  defstruct id: nil,
            number: nil,
            status: :pending,
            comment: nil,
            inserted_at: nil,
            updated_at: nil,
            # story context
            component: nil,
            tag: nil,
            module: nil,
            file: nil,
            story: nil,
            cell: nil,
            theme: nil,
            # forced design modes, %{"density" => "compact"}; empty for the defaults
            modes: %{},
            state: nil,
            width: nil,
            url: nil,
            # selection, in the preview iframe's CSS pixels
            kind: "element",
            rect: nil,
            point: nil,
            # re-locates the marker: %{"steps", "path", "frac", "index"}
            anchor: nil,
            elements: [],
            nearby_text: nil,
            selected_text: nil,
            # %{"width", "height", "bytes"}; the PNG is a separate file
            image: nil,
            # [%{"role" => "developer" | "claude" | "studio", "text", "status", "at"}]
            thread: [],
            # the agent request that carries it (Pyro.Studio.Agent)
            request_id: nil,
            delivery: nil,
            question: false,
            closed_at: nil,
            closed_by: nil

  @doc "Every status, in lifecycle order."
  def statuses, do: @statuses

  @doc "True for pending and acknowledged annotations."
  def open?(%__MODULE__{status: status}), do: status in @open

  @doc """
  Builds an annotation from the JSON that the Studio page posts. `stories` is the
  catalog that names the component, story and cell. Returns `{:ok, annotation}`
  or `{:error, message}`. The id, number and timestamps are left to the store.
  """
  def new(params, stories) when is_map(params) do
    comment = params["comment"]

    with {:comment, text} when is_binary(text) <- {:comment, comment && String.trim(comment)},
         {:comment, true} <- {:comment, text != ""},
         {:ok, c, s, cell} <-
           Library.lookup(stories, str(params["component"]), params["story"], params["cell"]) do
      {:ok,
       %__MODULE__{
         comment: String.slice(text, 0, @max_comment),
         component: c["name"],
         tag: c["tag"],
         module: c["module"],
         file: Library.source_path(c),
         story: s["name"],
         cell: cell["id"],
         theme: short(params["theme"]) || cell["theme"],
         modes: Library.valid_modes(stories, params["modes"]),
         state: short(params["state"]) || cell["state"],
         width: number(params["width"]),
         url: short(params["url"]),
         kind: if(params["kind"] == "region", do: "region", else: "element"),
         rect: rect(params["rect"]),
         point: point(params["point"]),
         anchor: bound(params["anchor"]),
         elements: params["elements"] |> list() |> Enum.take(@max_elements) |> bound(),
         nearby_text: text(params["nearby_text"]),
         selected_text: text(params["selected_text"])
       }}
    else
      {:comment, _} -> {:error, "comment is missing"}
      {:error, {:not_found, what}} -> {:error, "#{what} not found"}
    end
  end

  def new(_params, _stories), do: {:error, "annotation must be a JSON object"}

  @doc """
  Applies a lifecycle event (`:acknowledge`, `:resolve`, `:dismiss`, `:reopen`).
  Returns `{:ok, annotation}`, or `{:error, {:invalid_transition, status, event}}`
  when the current status does not allow it. `by` names who closed it.
  """
  def transition(%__MODULE__{status: status} = a, event, by \\ nil) do
    case Map.fetch(@transitions, event) do
      {:ok, {from, to}} ->
        if status in from do
          now = now()
          {:ok, %{put_status(a, to, now, by) | updated_at: now}}
        else
          {:error, {:invalid_transition, status, event}}
        end

      :error ->
        {:error, {:unknown_event, event}}
    end
  end

  defp put_status(a, to, now, by) when to in @closed,
    do: %{a | status: to, closed_at: now, closed_by: by && to_string(by), question: false}

  defp put_status(a, :pending, _now, _by),
    do: %{a | status: :pending, closed_at: nil, closed_by: nil, question: false}

  defp put_status(a, to, _now, _by), do: %{a | status: to}

  @doc """
  Records the agent's answer, which `Pyro.Studio.Agent` sends when its prompt ends.
  `"working"` acknowledges, `"done"` resolves and `"question"` acknowledges and
  flags the marker. A reply to a closed annotation joins the thread only.
  """
  def apply_reply(%__MODULE__{} = a, %{text: text, status: status} = reply) do
    a = add_message(a, "agent", text, status, reply[:at])

    {event, question} =
      case status do
        "done" -> {:resolve, false}
        "question" -> {:acknowledge, true}
        _ -> {:acknowledge, false}
      end

    case transition(a, event, :agent) do
      {:ok, a} -> %{a | question: question and a.status == :acknowledged}
      {:error, _} -> a
    end
  end

  @doc "Appends a message to the thread."
  def add_message(%__MODULE__{} = a, role, text, status \\ nil, at \\ nil) do
    message =
      %{"role" => role, "text" => String.slice(to_string(text), 0, @max_comment)}
      |> put_if("status", status)
      |> Map.put("at", iso(at || DateTime.utc_now()))

    %{a | thread: Enum.take(a.thread ++ [message], -100), updated_at: now()}
  end

  @doc "The string-keyed map that is stored on disk and returned by `get_annotation`."
  def to_map(%__MODULE__{} = a) do
    a
    |> Map.from_struct()
    |> Map.new(fn {k, v} ->
      {Atom.to_string(k),
       if(is_atom(v) and v not in [nil, true, false], do: Atom.to_string(v), else: v)}
    end)
  end

  @doc "Rebuilds an annotation from `to_map/1` output. Returns `nil` for broken data."
  def from_map(%{"id" => id, "status" => status} = map) when is_binary(id) do
    case Enum.find(@statuses, &(Atom.to_string(&1) == status)) do
      nil ->
        nil

      status ->
        fields =
          for key <- Map.keys(%__MODULE__{}),
              key != :__struct__,
              Map.has_key?(map, Atom.to_string(key)),
              into: %{},
              do: {key, map[Atom.to_string(key)]}

        struct(__MODULE__, %{fields | status: status})
    end
  end

  def from_map(_), do: nil

  @doc "The compact form that the previews use to draw markers."
  def marker(%__MODULE__{} = a) do
    %{
      id: a.id,
      number: a.number,
      status: Atom.to_string(a.status),
      question: a.question,
      delivery: a.delivery,
      comment: a.comment,
      story: a.story,
      cell: a.cell,
      kind: a.kind,
      rect: a.rect,
      point: a.point,
      anchor: a.anchor,
      thread: Enum.map(a.thread, &Map.take(&1, ["role", "text", "status"]))
    }
  end

  @doc """
  The text that reaches the agent: the comment, the story context,
  the element paths with their key styles, and how to get the rest.
  """
  def summary(%__MODULE__{} = a) do
    [
      "Annotation ##{a.number} on #{a.module} (`<#{a.tag}>`, source #{a.file || "unknown"}).",
      story_line(a),
      "",
      quote_lines(a.comment),
      "",
      selection_line(a),
      elements_block(a.elements),
      selected_text_line(a.selected_text),
      "",
      ~s[Call get_annotation("#{a.id}") for the full context and the image.]
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp story_line(a) do
    ~s[Story "#{a.story}", cell "#{a.cell}" (theme #{a.theme || "default"}#{modes_text(a.modes)}, state #{a.state || "rest"}] <>
      width_suffix(a.width) <> "."
  end

  defp modes_text(modes) when is_map(modes) and map_size(modes) > 0,
    do: Enum.map_join(Enum.sort(modes), fn {name, value} -> ", #{name} #{value}" end)

  defp modes_text(_modes), do: ""

  defp width_suffix(nil), do: ")"
  defp width_suffix(width), do: ", preview #{fmt(width)}px wide)"

  defp selection_line(a), do: "Selection: #{a.kind}#{rect_text(a.rect)}. " <> image_text(a.image)

  defp rect_text(%{"x" => x, "y" => y, "width" => w, "height" => h}),
    do: " at #{fmt(x)},#{fmt(y)} #{fmt(w)}x#{fmt(h)} (iframe CSS px)"

  defp rect_text(_), do: ""

  defp image_text(nil), do: "No image (capture was off)."
  defp image_text(false), do: "No image (capture was off)."
  defp image_text(_), do: "Image attached."

  defp elements_block(elements) do
    lines =
      elements
      |> Enum.take(6)
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {e, i} -> element_line(e, i) end)

    if lines != "", do: "Elements:\n" <> lines <> more_elements(length(elements))
  end

  defp more_elements(count) when count > 6, do: "\n…and #{count - 6} more"
  defp more_elements(_count), do: ""

  defp selected_text_line(nil), do: nil
  defp selected_text_line(false), do: nil
  defp selected_text_line(text), do: ~s[Selected text: "#{String.slice(text, 0, 200)}"]

  @key_styles ~w(display inline-size block-size padding margin border-radius background-color color font-size font-weight gap)

  defp element_line(e, i) do
    path = e["path"] || e["tag"] || "?"
    styles = styles_text(e["styles"] || %{})
    vars = vars_text(e["vars"] || %{})

    "#{i}. #{path}#{host_text(e["host"])}" <>
      prefixed("\n   ", styles) <> prefixed("\n   vars: ", vars) <> element_text(e["text"])
  end

  defp host_text(%{"tag" => tag} = host) do
    props =
      (host["props"] || %{})
      |> Enum.take(6)
      |> Enum.map_join("", &prop_text/1)

    " (host <#{tag}#{props}>)"
  end

  defp host_text(_), do: ""

  defp prop_text({k, ""}), do: " #{k}"
  defp prop_text({k, v}), do: ~s( #{k}="#{v}")

  defp styles_text(given) do
    @key_styles
    |> Enum.map(&{&1, given[&1]})
    |> Enum.filter(fn {k, v} ->
      is_binary(v) and k in @key_styles and v not in ["", "normal", "none", "0px", "auto"]
    end)
    |> Enum.map_join("; ", fn {k, v} -> "#{k} #{v}" end)
  end

  defp vars_text(vars) do
    vars
    |> Enum.take(6)
    |> Enum.map_join("; ", fn {k, v} -> "#{k}: #{v}" end)
  end

  defp prefixed(_prefix, ""), do: ""
  defp prefixed(prefix, text), do: prefix <> text

  defp element_text(text) when text in [nil, ""], do: ""
  defp element_text(text), do: ~s[\n   text: "#{String.slice(text, 0, 80)}"]

  defp quote_lines(text), do: text |> String.split("\n") |> Enum.map_join("\n", &("> " <> &1))

  defp fmt(n) when is_float(n),
    do: n |> Float.round(1) |> then(&if(&1 == trunc(&1), do: trunc(&1), else: &1))

  defp fmt(n), do: n

  # Bounding ------------------------------------------------------------------

  @doc """
  Bounds untrusted client data: strings are truncated, lists and maps capped and
  nesting limited. Keeps strings, numbers, booleans, lists and maps.
  """
  def bound(value, depth \\ 0)
  def bound(_value, depth) when depth > @max_depth, do: nil
  def bound(value, _depth) when is_binary(value), do: String.slice(value, 0, @max_string)
  def bound(value, _depth) when is_number(value) or is_boolean(value) or is_nil(value), do: value

  def bound(value, depth) when is_list(value),
    do: value |> Enum.take(@max_list) |> Enum.map(&bound(&1, depth + 1))

  def bound(value, depth) when is_map(value) do
    value
    |> Enum.filter(fn {k, _} -> is_binary(k) end)
    |> Enum.take(@max_keys)
    |> Map.new(fn {k, v} -> {String.slice(k, 0, 80), bound(v, depth + 1)} end)
  end

  def bound(_value, _depth), do: nil

  defp rect(%{} = r) do
    with x when is_number(x) <- r["x"],
         y when is_number(y) <- r["y"],
         w when is_number(w) <- r["width"],
         h when is_number(h) <- r["height"] do
      %{"x" => x, "y" => y, "width" => w, "height" => h}
    else
      _ -> nil
    end
  end

  defp rect(_), do: nil

  defp point(%{"x" => x, "y" => y}) when is_number(x) and is_number(y), do: %{"x" => x, "y" => y}
  defp point(_), do: nil

  defp list(l) when is_list(l), do: l
  defp list(_), do: []

  defp short(s) when is_binary(s) and s != "", do: String.slice(s, 0, @max_string)
  defp short(_), do: nil

  defp text(s) when is_binary(s) do
    case String.trim(s) do
      "" -> nil
      t -> String.slice(t, 0, @max_text)
    end
  end

  defp text(_), do: nil

  defp number(n) when is_number(n), do: n
  defp number(_), do: nil

  defp str(s) when is_binary(s), do: s
  defp str(_), do: ""

  defp put_if(map, _k, nil), do: map
  defp put_if(map, k, v), do: Map.put(map, k, v)

  defp now, do: iso(DateTime.utc_now())
  defp iso(%DateTime{} = dt), do: dt |> DateTime.truncate(:second) |> DateTime.to_iso8601()
  defp iso(s) when is_binary(s), do: s
end
