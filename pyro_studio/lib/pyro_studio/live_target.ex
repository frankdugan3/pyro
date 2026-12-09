defmodule Pyro.Studio.LiveTarget do
  @moduledoc """
  Renders a story cell with the generated LiveView function components.

  Studio does not depend on the generated package: it compiles the sources
  of `live/lib` below the dist root into its own VM, again whenever one of
  them changes, and renders a cell as LiveView would, with `~H` and
  `Phoenix.HTML.Safe`. The call is built from `stories.json`: each prop
  value is written for its type (a list of maps gets atom keys, as the
  template reads them), and the slot content becomes the inner block and
  `<:name>` entries.
  """

  @key {__MODULE__, :stamp}

  @doc "Renders `cell` of `component` (from `stories.json`). Returns `{:ok, html}` or `{:error, message}`."
  def render(stories, component, cell, dist \\ Pyro.Studio.dist_path()) do
    with :ok <- compile(dist),
         {:ok, code} <-
           code(
             stories,
             component,
             cell["props"] || %{},
             cell["slots"] || %{},
             cell["handles"] || [],
             cell["frame"]
           ) do
      # `~H` compiles inside a function, so the call goes into a module of
      # its own, which is purged after the render.
      module = Module.concat(Pyro.Studio.LivePreview, "P#{System.unique_integer([:positive])}")

      [{^module, _}] =
        Code.compile_string("defmodule #{inspect(module)} do\n#{code}\nend", "studio-preview")

      render = fn ->
        %{} |> module.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
      end

      try do
        # A cell renders in its locale and zone, as the page's on_mount
        # puts them.
        put_locale(stories, cell)

        {:ok,
         if(cell["locale"], do: Gettext.with_locale(cell["locale"], render), else: render.())}
      after
        :code.purge(module)
        :code.delete(module)
      end
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  @doc """
  A module whose `render/1` renders `cell` of `component`, compiled once
  for its code and kept loaded, for a LiveView that renders it again
  (`Pyro.Studio.Web.PreviewLive`). Returns `{:ok, module}` or
  `{:error, message}`.

  `uploads` names the component's upload props (`live_view: :upload`)
  that get the LiveView's upload of the same name: `upload={@uploads.upload}`.
  `render/1` then takes the LiveView's assigns.
  """
  def module(stories, component, cell, dist \\ Pyro.Studio.dist_path(), uploads \\ []) do
    with :ok <- compile(dist),
         {:ok, code} <-
           code(
             stories,
             component,
             cell["props"] || %{},
             cell["slots"] || %{},
             cell["handles"] || [],
             cell["frame"],
             uploads
           ) do
      # A name of the code and the compile: `phash2` (27 bits) let two cells
      # of a library share a module, and one rendered the other's preview.
      hash =
        :sha256
        |> :crypto.hash(:erlang.term_to_binary({code, :persistent_term.get(@key, nil)}))
        |> binary_part(0, 12)
        |> Base.encode16()

      module = Module.concat(Pyro.Studio.LivePreview, "C#{hash}")

      compile_once(module, code)
      {:ok, module}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  # Two previews of one cell at once compile it once: the second, which
  # waited for the lock, finds it loaded.
  defp compile_once(module, code) do
    unless Code.ensure_loaded?(module),
      do: :global.trans({{__MODULE__, module}, self()}, fn -> compile_loose(module, code) end)
  end

  defp compile_loose(module, code) do
    unless Code.ensure_loaded?(module),
      do: Code.compile_string("defmodule #{inspect(module)} do\n#{code}\nend", "studio-preview")
  end

  @doc """
  Puts the locale and the zone of `cell` into this process, through the
  library's generated `<Lib>.Live.Locale` (`stories.json`'s
  `live_locale`): the cell's, else the default locale and UTC, as the
  Solid preview renders it.
  """
  def put_locale(stories, cell) do
    with name when is_binary(name) <- stories["live_locale"],
         module = Module.concat([name]),
         true <- Code.ensure_loaded?(module) and function_exported?(module, :put, 2) do
      module.put(
        cell["locale"] || stories["default_locale"] || "en",
        cell["time_zone"] || "Etc/UTC"
      )
    end

    :ok
  end

  @doc """
  Compiles the function components of `live/lib` when one of them changed
  since the last compile. Returns `:ok` or `{:error, message}`.
  """
  def compile(dist) do
    files = dist |> Path.join("live/lib/**/*.ex") |> Path.wildcard() |> Enum.sort()
    stamp = Enum.map(files, &{&1, File.stat!(&1).mtime})

    cond do
      files == [] ->
        {:error,
         "no LiveView output in #{Path.join(dist, "live")}; run `mix pyro.gen` with the LiveView framework"}

      :persistent_term.get(@key, nil) == stamp ->
        :ok

      true ->
        :global.trans({__MODULE__, self()}, fn -> do_compile(dist, files, stamp) end)
    end
  end

  defp do_compile(dist, files, stamp) do
    previous = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      # Gettext reads the PO files when its backend compiles, from a path
      # relative to the current directory: the backend gets the dist's own.
      {backends, files} =
        Enum.split_with(files, &(File.read!(&1) =~ "use Gettext.Backend"))

      for file <- backends do
        priv = Path.join(Path.expand(dist), "live/priv/gettext")

        file
        |> File.read!()
        |> String.replace(
          ~r/use Gettext\.Backend, otp_app: (:\w+)/,
          "use Gettext.Backend, otp_app: \\1, priv: #{inspect(priv)}"
        )
        |> Code.compile_string(file)
      end

      case Kernel.ParallelCompiler.compile(files, return_diagnostics: true) do
        {:ok, _modules, _} ->
          :persistent_term.put(@key, stamp)
          :ok

        {:error, errors, _} ->
          {:error,
           Enum.map_join(errors, "\n", &"#{&1.file}:#{inspect(&1.position)}: #{&1.message}")}
      end
    after
      Code.put_compiler_option(:ignore_module_conflict, previous)
    end
  end

  @doc """
  The Elixir code that renders a component with its props and slots, in
  the story's `frame` (`"ul"`), if any.
  """
  def code(stories, component, props, slots, handles \\ [], frame \\ nil, uploads \\ []) do
    # The ids of the cell's components count from 1, in order.
    Process.put({__MODULE__, :ids}, %{})

    with {:ok, call, modules} <- call(stories, component, props, slots, handles, uploads) do
      call = framed(call, frame)
      imports = modules |> Enum.uniq() |> Enum.map_join("\n", &"import #{&1}")

      # A component named like one of Phoenix's (`link`) excludes Phoenix's.
      functions =
        for c <- stories["components"] || [],
            %{"module" => m, "function" => f} <- [c["targets"]["live_view"]],
            m in modules,
            f in ~w(link form inputs_for live_title focus_wrap dynamic_tag async_result),
            do: "#{f}: 1"

      except =
        if functions == [],
          do: "",
          else: "\nimport Phoenix.Component, except: [#{Enum.join(functions, ", ")}]"

      {:ok,
       """
       use Phoenix.Component#{except}
       #{imports}

       def render(assigns) do
         ~H\"\"\"
         #{call}
         \"\"\"
       end
       """}
    end
  end

  defp call(stories, component, props, slots, handles, uploads \\ []) do
    case component["targets"]["live_view"] do
      %{"module" => module, "function" => function} ->
        types = Map.new(component["props"] || [], &{&1["name"], &1["type"]})

        attrs =
          for {name, value} <- Enum.sort(props),
              value != nil,
              name not in uploads,
              do: attr(name, value, Map.get(types, name))

        # A handled event gets its own name as the event.
        attrs = attrs ++ Enum.map(handles, &~s(on_#{&1}="#{&1}"))

        # An upload prop gets the LiveView's upload of its name.
        attrs =
          attrs ++
            for name <- uploads,
                Map.get(types, name) == "upload",
                do: "#{name}={@uploads.#{name}}"

        # A component with part ids needs its `id`; the same one each time,
        # so a LiveView preview that renders again keeps its elements.
        attrs =
          if component["uses_id"],
            do: [~s(id="#{next_id(component["name"])}") | attrs],
            else: attrs

        {inner, named} = Map.pop(slots, "inner_block")

        {body, children} =
          Enum.reduce(Enum.sort(named), {"", []}, fn {name, content}, {acc, mods} ->
            cond do
              name in (component["member_slots"] || []) ->
                {acc <> member_entries(stories, name, content), mods}

              # A slot with entries: `<:col id="name" :let={arg}>...</:col>`.
              is_list(content) and content != [] and
                  Enum.all?(content, &match?(%{"attrs" => _}, &1)) ->
                Enum.reduce(content, {acc, mods}, fn %{"attrs" => a, "content" => c},
                                                     {acc, mods} ->
                  attrs = for {k, v} <- Enum.sort(a), v != nil, do: " " <> attr(k, v, :entry)

                  {let, c} =
                    case c do
                      %{"let" => inner} ->
                        {if(reads_arg?(inner), do: " :let={arg}", else: ""), inner}

                      other ->
                        {"", other}
                    end

                  {text, more} = content(stories, c)
                  {acc <> entry_tag(name, Enum.join(attrs), let, text), mods ++ more}
                end)

              true ->
                # A slot with an argument names it when its content reads it.
                {let, content} =
                  case content do
                    %{"let" => inner} ->
                      {if(reads_arg?(inner), do: " :let={arg}", else: ""), inner}

                    other ->
                      {"", other}
                  end

                {text, more} = content(stories, content)
                {acc <> "<:#{name}#{let}>#{text}</:#{name}>", mods ++ more}
            end
          end)

        {inner_text, inner_mods} = if inner, do: content(stories, inner), else: {"", []}
        body = body <> inner_text
        open = "<.#{function}" <> Enum.map_join(attrs, &(" " <> &1))
        html = if body == "", do: open <> " />", else: open <> ">" <> body <> "</.#{function}>"
        {:ok, html, [module | children ++ inner_mods]}

      _ ->
        {:error, "#{component["name"]} has no LiveView output"}
    end
  end

  @doc """
  `html` in a story's frame: `<ul>html</ul>` for `"ul"`, a
  `<div role="listbox">` for `"listbox"`. Only the frames of
  `Pyro.IR.Story.frames/0`; no frame for nil or another value.
  """
  def framed(html, frame) do
    if frame in Pyro.IR.Story.frames() do
      {open, close} = Pyro.IR.Story.frame_tags(frame)
      open <> html <> close
    else
      html
    end
  end

  # An entry of a slot with entries. One without content is closed, as an
  # app writes it, so the slot's fallback shows (`inner_block` is nil).
  defp entry_tag(name, attrs, "", ""), do: "<:#{name}#{attrs} />"
  defp entry_tag(name, attrs, let, text), do: "<:#{name}#{attrs}#{let}>#{text}</:#{name}>"

  # A family root's members, as slot entries: `<:tab value="a">A</:tab>`.
  defp member_entries(stories, name, list) when is_list(list) do
    Enum.map_join(list, fn
      %{"component" => _} = child ->
        attrs =
          for {k, v} <- Enum.sort(child["props"] || %{}), v != nil, do: " " <> attr(k, v, nil)

        {inner, _} = content(stories, (child["slots"] || %{})["inner_block"] || "")
        "<:#{name}#{Enum.join(attrs)}>#{inner}</:#{name}>"

      text when is_binary(text) ->
        escape(text)
    end)
  end

  defp member_entries(stories, _name, other), do: elem(content(stories, other), 0)

  # `nav-group`, then `nav-group-2`: the same each time the cell renders.
  defp next_id(name) do
    ids = Process.get({__MODULE__, :ids}, %{})
    n = Map.get(ids, name, 0) + 1
    Process.put({__MODULE__, :ids}, Map.put(ids, name, n))
    if n == 1, do: name, else: "#{name}-#{n}"
  end

  defp reads_arg?(%{"arg" => _}), do: true
  defp reads_arg?(%{"let" => _}), do: false
  defp reads_arg?(map) when is_map(map), do: Enum.any?(Map.values(map), &reads_arg?/1)
  defp reads_arg?(list) when is_list(list), do: Enum.any?(list, &reads_arg?/1)
  defp reads_arg?(_), do: false

  defp arg_read(path), do: Enum.join(["arg" | path], ".")

  defp content(_stories, text) when is_binary(text), do: {escape(text), []}

  defp content(stories, list) when is_list(list) do
    Enum.reduce(list, {"", []}, fn
      text, {acc, mods} when is_binary(text) ->
        {acc <> escape(text), mods}

      %{"arg" => path}, {acc, mods} ->
        {acc <> "{#{arg_read(path)}}", mods}

      %{"component" => name} = child, {acc, mods} ->
        case Pyro.Studio.Library.component(stories, name) do
          nil ->
            {acc, mods}

          c ->
            {:ok, html, more} =
              call(
                stories,
                c,
                child["props"] || %{},
                child["slots"] || %{},
                child["handles"] || []
              )

            {acc <> html, mods ++ more}
        end
    end)
  end

  defp content(_stories, _), do: {"", []}

  defp attr(name, %{"arg" => path}, _type) when is_list(path), do: "#{name}={#{arg_read(path)}}"
  defp attr(name, true, _type), do: name
  defp attr(name, false, _type), do: "#{name}={false}"
  defp attr(name, value, _type) when is_binary(value), do: ~s(#{name}="#{escape_attr(value)}")
  defp attr(name, value, _type) when is_number(value), do: "#{name}={#{inspect(value)}}"
  defp attr(name, value, type), do: "#{name}={#{inspect(elixir(value, type))}}"

  # JSON values in the shape the template reads: map fields are atoms.
  defp elixir(value, %{"optional" => type}), do: elixir(value, type)

  defp elixir(value, %{"list" => item}) when is_list(value),
    do: Enum.map(value, &elixir(&1, item))

  defp elixir(value, %{"map" => fields}) when is_map(value) do
    Map.new(value, fn {k, v} -> {String.to_atom(k), elixir(v, fields[k])} end)
  end

  # An entry's field (stories.json gives no entry types): its maps' fields
  # are atoms, at any depth.
  defp elixir(value, :entry) when is_list(value), do: Enum.map(value, &elixir(&1, :entry))

  defp elixir(value, :entry) when is_map(value),
    do: Map.new(value, fn {k, v} -> {String.to_atom(k), elixir(v, :entry)} end)

  defp elixir(value, _type), do: value

  defp escape(text),
    do:
      text
      |> String.replace("&", "&amp;")
      |> String.replace("<", "&lt;")
      |> String.replace("{", "&#123;")

  defp escape_attr(text), do: String.replace(text, "\"", "&quot;")
end
