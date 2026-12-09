defmodule Pyro.Studio.MCP.Tools do
  @moduledoc """
  The work behind each MCP tool, free of protocol details.
  Every function takes an argument map with atom keys and returns
  `{:ok, contents}` or `{:error, message}`. A content is `{:text, binary}`,
  `{:json, term}` or `{:image, png}`.
  """

  alias Pyro.Studio.Annotation
  alias Pyro.Studio.Annotations
  alias Pyro.Studio.Axe
  alias Pyro.Studio.Capture
  alias Pyro.Studio.Edit
  alias Pyro.Studio.Generator
  alias Pyro.Studio.Library
  alias Pyro.Studio.Scaffold
  alias Pyro.Studio.Source
  alias Pyro.Studio.Specs
  alias Pyro.Studio.Tests
  alias Pyro.Studio.Visual

  @guidelines_uri "pyro://design/guidelines"

  # Read tools

  @doc "Every component with tag, module, source, compile status and stories."
  def list_components(_args \\ %{}) do
    stories = Library.stories()
    result = Generator.latest()

    components =
      Enum.map(stories["components"], fn c ->
        %{
          name: c["name"],
          tag: c["tag"],
          module: c["module"],
          source: c["source"],
          description: c["description"],
          status: Generator.status_for(result, c),
          errors:
            result |> Generator.diagnostics_for(c) |> Enum.count(&(&1["severity"] == "error")),
          stories: Enum.map(c["stories"] || [], & &1["name"])
        }
      end)

    {:ok,
     [
       {:json,
        %{
          prefix: stories["prefix"],
          themes: stories["themes"],
          default_theme: stories["default_theme"],
          modes: stories["modes"] || [],
          last_run: result && Map.take(result, ["status", "ran_at"]),
          components: components
        }}
     ]}
  end

  @doc """
  The directives, handlers and functions that a template can write
  (`Pyro.Studio.Directives`), those whose name starts with `prefix` when
  given.
  """
  def list_directives(args \\ %{}) do
    prefix = args[:prefix] || ""

    entries =
      for e <- Pyro.Studio.Directives.all(), String.starts_with?(e.name, prefix) do
        e |> Map.update!(:kind, &Atom.to_string/1) |> Map.reject(fn {_k, v} -> is_nil(v) end)
      end

    {:ok, [{:json, %{directives: entries}}]}
  end

  @doc "The DSL source and an IR summary of one component."
  def get_component(args) do
    with {:ok, c} <- fetch_component(args[:component]) do
      {:ok, [{:text, source_block(c)}, {:json, component_summary(c, Generator.latest())}]}
    end
  end

  defp source_block(c) do
    case c["source"] && Source.read(c["source"]) do
      {:ok, text} -> "# #{c["source"]}\n\n```elixir\n#{text}```"
      _ -> "Source file #{inspect(c["source"])} could not be read."
    end
  end

  # From `stories.json`: the API, the parts, the targets and the stories.
  defp component_summary(c, result) do
    %{
      name: c["name"],
      tag: c["tag"],
      module: c["module"],
      source: c["source"],
      description: c["description"],
      guide: c["guide"],
      status: Generator.status_for(result, c),
      props: c["props"] || [],
      events: c["events"] || [],
      slots: c["slots"] || [],
      parts: c["parts"] || [],
      targets: c["targets"] || %{},
      stories: Enum.map(c["stories"] || [], &story_summary/1),
      expectations: Enum.map(c["expectations"] || [], & &1["name"]),
      diagnostics: result |> Generator.diagnostics_for(c) |> Enum.map(& &1["message"])
    }
  end

  defp story_summary(s) do
    %{
      name: s["name"],
      description: s["description"],
      cells: Enum.map(s["cells"] || [], & &1["id"])
    }
  end

  @doc "Searches design tokens by name or path substring, with a value per theme."
  def design_tokens(args) do
    case Library.tokens() do
      nil ->
        {:error,
         "#{Pyro.Studio.dist_path("design/tokens.dtcg.json")} not found. Run validate first."}

      tokens ->
        themes = Library.stories()["themes"] || []
        query = (args[:query] || "") |> String.downcase()
        limit = args[:limit] || 50

        matches =
          tokens
          |> flatten_tokens(themes)
          |> Enum.filter(fn t ->
            query == "" or String.contains?(t.path, query) or String.contains?(t.css, query)
          end)
          |> only_theme(args[:theme])

        {:ok, [{:json, %{count: length(matches), tokens: Enum.take(matches, limit)}}]}
    end
  end

  defp only_theme(tokens, nil), do: tokens
  defp only_theme(tokens, false), do: tokens

  defp only_theme(tokens, theme),
    do: Enum.map(tokens, &%{&1 | values: Map.take(&1.values, [theme])})

  @doc """
  Flattens a DTCG document into tokens with values per theme.
  Top-level groups named after a theme (or a `sets` map) are read as one set per theme.
  """
  def flatten_tokens(doc, themes \\ []) do
    sets =
      cond do
        is_map(doc["sets"]) ->
          doc["sets"]

        (keys = Map.keys(doc) |> Enum.filter(&(&1 in (themes ++ ["light", "dark"])))) != [] ->
          Map.take(doc, keys)

        true ->
          %{"default" => doc}
      end

    sets
    |> Enum.flat_map(fn {theme, tree} ->
      walk(tree, [], nil) |> Enum.map(&Map.put(&1, :theme, theme))
    end)
    |> Enum.group_by(& &1.path)
    |> Enum.map(fn {path, entries} ->
      first = hd(entries)

      %{
        path: path,
        css: "--" <> String.replace(path, ".", "-"),
        type: first.type,
        description: first.description,
        values: Map.new(entries, &{&1.theme, &1.value})
      }
    end)
    |> Enum.sort_by(& &1.path)
  end

  defp walk(%{"$value" => value} = node, path, inherited_type) do
    [
      %{
        path: path |> Enum.reverse() |> Enum.join(".") |> String.downcase(),
        value: value,
        type: node["$type"] || inherited_type,
        description: node["$description"]
      }
    ]
  end

  defp walk(%{} = group, path, inherited_type) do
    type = group["$type"] || inherited_type

    Enum.flat_map(group, fn
      {"$" <> _, _} -> []
      {key, %{} = child} -> walk(child, [key | path], type)
      _ -> []
    end)
  end

  defp walk(_, _, _), do: []

  @doc "Creates a component with `mix pyro.gen.component`, then validates the library."
  def scaffold_component(args) do
    params = %{
      "module" => args[:module],
      "name" => args[:name],
      "description" => args[:description],
      "guide" => args[:guide],
      "from" => args[:from]
    }

    case Scaffold.create(params) do
      {:ok, info} ->
        {:ok, contents} = validate()

        created =
          "Created #{info.module} (name :#{info.name}) in #{Path.join("pyro_components", info.file)}."

        {:ok, [{:text, created} | contents]}

      {:error, message} ->
        {:error, message}
    end
  end

  @doc "Runs the generator and returns its diagnostics."
  def validate(_args \\ %{}) do
    result = Generator.run()
    {:ok, validation_contents(result)}
  end

  defp validation_contents(result) do
    summary = %{
      status: result["status"],
      written: result["written"],
      components: result["components"],
      diagnostics:
        Enum.map(result["diagnostics"] || [], fn d ->
          Map.take(d, [
            "severity",
            "code",
            "module",
            "file",
            "line",
            "column",
            "path",
            "why",
            "fix",
            "suggestions"
          ])
        end)
    }

    messages =
      case result["diagnostics"] do
        [] -> "No diagnostics."
        ds -> Enum.map_join(ds, "\n\n", &(&1["message"] || &1["why"] || ""))
      end

    [{:json, summary}, {:text, messages}]
  end

  # Capture tools

  # Every capture tool goes through `Pyro.Studio.Capture`: the Studio page open in the
  # developer's browser renders the cell, captures it and uploads the result.

  @doc "One story cell as a PNG."
  def screenshot(args) do
    with {:ok, shot, meta} <- capture_cell(args) do
      {:ok,
       [{:image, shot.png}, {:json, meta |> Map.merge(capture_meta(shot)) |> with_notes(args)}]}
    end
  end

  @doc "Every cell of a story in one labelled grid image."
  def contact_sheet(args) do
    with {:ok, c} <- fetch_component(args[:component]),
         {:ok, story} <- fetch_story(c, args[:story]),
         {:ok, shots} <- capture_story(c, story, args),
         {:ok, sheet} <-
           Visual.contact_sheet(
             Enum.map(shots, fn {cell, shot} -> {cell["label"] || cell["id"], shot.png} end),
             columns: args[:columns]
           ) do
      errors =
        for {cell, shot} <- shots, (errors = console_errors(shot)) != [], into: %{} do
          {cell["id"], errors}
        end

      {:ok,
       [
         {:image, sheet.png},
         {:json,
          %{
            component: c["name"],
            story: story["name"],
            labels_drawn: sheet.labels?,
            legend: sheet.legend,
            console_errors: errors,
            capture: shots |> List.first() |> elem(1) |> capture_details()
          }
          |> with_notes(args)}
       ]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  @doc "Shadow DOM and computed styles of named parts."
  def snapshot(args) do
    with {:ok, params, meta} <- cell_target(args),
         {:ok, snap} <- Capture.request(:snapshot, params) do
      {:ok, [{:json, meta |> Map.merge(%{snapshot: snap}) |> with_notes(args)}]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  @doc """
  An axe-core audit of one story cell, or with `all: true` of every cell of a
  component (or of the library) up to `limit`, as a summary by rule.
  """
  def a11y_audit(%{all: true} = args) do
    with {:ok, cells} <- audit_cells(args),
         {:ok, _path} <- Axe.ensure(),
         {:ok, summary} <- audit_all(cells, args) do
      {:ok, [{:json, summary}]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  def a11y_audit(args) do
    with {:ok, _component} <- fetch_component(args[:component]),
         {:ok, _path} <- Axe.ensure(),
         {:ok, meta, audit} <- audit_cell(args) do
      {:ok, [{:json, meta |> Map.put(:audit, format_audit(audit)) |> with_notes(args)}]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  @audit_limit 40
  @audit_max 200
  @audit_nodes 10
  @audit_html 300
  @audit_list 10

  defp audit_cell(args) do
    with {:ok, params, meta} <- cell_target(args),
         {:ok, audit} <- Capture.request(:a11y, Map.put(params, :script, Axe.url())) do
      {:ok, meta, audit}
    end
  end

  # Every {component, story, cell} in scope: one component (optionally one story)
  # or the whole library.
  defp audit_cells(args) do
    components =
      case args[:component] do
        nil -> {:ok, Library.stories()["components"] || []}
        key -> with {:ok, c} <- fetch_component(key), do: {:ok, [c]}
      end

    with {:ok, components} <- components do
      cells =
        for c <- components,
            s <- c["stories"] || [],
            args[:story] in [nil, s["name"]],
            cell <- s["cells"] || [],
            do: {c["name"], s["name"], cell["id"]}

      if cells == [],
        do: {:error, "no story cells to audit: #{inspect(Map.take(args, [:component, :story]))}"},
        else: {:ok, cells}
    end
  end

  # Fatal errors stop the run: no later cell can succeed.
  @fatal [:no_capture_agent, :stdio_capture, :capture_not_started, :agent_gone]

  defp audit_all(cells, args) do
    limit = args[:limit] |> Kernel.||(@audit_limit) |> max(1) |> min(@audit_max)
    {todo, over} = Enum.split(cells, limit)
    deadline = System.monotonic_time(:millisecond) + audit_budget()
    overrides = Map.take(args, [:theme, :modes, :state, :part, :width])

    {results, stop} =
      Enum.reduce_while(todo, {[], nil}, fn cell, {acc, nil} ->
        if System.monotonic_time(:millisecond) > deadline do
          {:halt, {acc, {cell, "the run took longer than #{audit_budget()} ms"}}}
        else
          run_audit_cell(cell, overrides, acc)
        end
      end)

    results = Enum.reverse(results)
    done = MapSet.new(results, fn {cell, _} -> cell end)

    rest =
      case stop do
        nil -> []
        {_cell, _why} -> Enum.reject(todo, &MapSet.member?(done, &1))
      end

    skipped =
      [
        rest != [] && {rest, elem(stop, 1)},
        over != [] &&
          {over,
           "the limit is #{limit} cells; pass a component, a story or a higher limit (at most #{@audit_max})"}
      ]
      |> Enum.filter(& &1)

    case {results, stop} do
      {[], {_cell, why}} -> {:error, why}
      _ -> {:ok, results |> summarize_audits(args) |> put_skipped(skipped)}
    end
  end

  defp run_audit_cell({component, story, cell} = key, overrides, acc) do
    args = Map.merge(overrides, %{component: component, story: story, cell: cell})

    case audit_cell(args) do
      {:ok, meta, audit} ->
        {:cont, {[{key, {:ok, meta, format_audit(audit)}} | acc], nil}}

      {:error, reason} when reason in @fatal ->
        {:halt, {acc, {key, format_error(reason)}}}

      {:error, reason} ->
        {:cont, {[{key, {:error, format_error(reason)}} | acc], nil}}
    end
  end

  defp audit_budget, do: Application.get_env(:pyro_studio, :a11y_budget, 240_000)

  defp summarize_audits(results, args) do
    audits = for {key, {:ok, meta, audit}} <- results, do: {cell_name(key), meta, audit}
    errors = for {key, {:error, message}} <- results, do: %{cell: cell_name(key), error: message}
    dirty = Enum.count(audits, fn {_, _, a} -> a.violations != [] end)

    %{
      scope: %{component: args[:component] || "(library)", story: args[:story]},
      axe_version: audits |> Enum.find_value(fn {_, _, a} -> a.axe_version end),
      cells_audited: length(audits),
      cells_clean: length(audits) - dirty,
      cells_with_violations: dirty,
      rules: group_rules(audits, :violations),
      incomplete: group_rules(audits, :incomplete),
      errors: errors
    }
    |> Map.reject(fn {k, v} -> k == :errors and v == [] end)
  end

  @impact_order %{"critical" => 0, "serious" => 1, "moderate" => 2, "minor" => 3}

  # One entry per axe rule, with the cells where it fails and the first node as an example.
  defp group_rules(audits, key) do
    audits
    |> Enum.flat_map(fn {name, _meta, audit} -> Enum.map(Map.fetch!(audit, key), &{name, &1}) end)
    |> Enum.group_by(fn {_name, rule} -> rule.id end)
    |> Enum.map(fn {id, [{first_cell, first} | _] = hits} ->
      cells = hits |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

      %{
        id: id,
        impact: first.impact,
        help: first.help,
        helpUrl: first.helpUrl,
        cell_count: length(cells),
        cells: Enum.take(cells, @audit_list),
        nodes: hits |> Enum.map(fn {_, rule} -> rule.node_count end) |> Enum.sum(),
        example: example(first_cell, first)
      }
    end)
    |> Enum.sort_by(&{Map.get(@impact_order, &1.impact, 4), -&1.cell_count, &1.id})
  end

  defp example(cell, rule) do
    case rule.nodes do
      [node | _] -> Map.put(node, :cell, cell)
      [] -> %{cell: cell}
    end
  end

  defp put_skipped(summary, []), do: summary

  defp put_skipped(summary, groups) do
    skipped =
      Enum.map(groups, fn {cells, why} ->
        %{
          count: length(cells),
          reason: why,
          cells: cells |> Enum.take(@audit_list * 2) |> Enum.map(&cell_name/1)
        }
      end)

    Map.put(summary, :skipped, skipped)
  end

  defp cell_name({component, story, cell}), do: "#{component}/#{story}/#{cell}"

  @doc """
  Bounds and normalizes the audit that the browser uploaded: the axe version,
  counts, and per rule `id`, `impact`, `help`, `helpUrl` and up to 10 nodes
  (`target`, `html` cut to 300 characters, `failureSummary`).
  """
  def format_audit(audit) do
    violations = audit |> Map.get("violations") |> rules()
    incomplete = audit |> Map.get("incomplete") |> rules()
    counts = if is_map(audit["counts"]), do: audit["counts"], else: %{}

    %{
      axe_version: audit["axe_version"],
      passed: violations == [],
      counts: %{
        violations: length(violations),
        violation_nodes: violations |> Enum.map(& &1.node_count) |> Enum.sum(),
        incomplete: length(incomplete),
        passes: counts["passes"],
        inapplicable: counts["inapplicable"]
      },
      violations: violations,
      incomplete: incomplete
    }
  end

  defp rules(list) when is_list(list), do: list |> Enum.filter(&is_map/1) |> Enum.map(&rule/1)
  defp rules(_), do: []

  defp rule(r) do
    nodes = if is_list(r["nodes"]), do: Enum.filter(r["nodes"], &is_map/1), else: []

    count =
      if is_integer(r["node_count"]), do: max(r["node_count"], length(nodes)), else: length(nodes)

    %{
      id: to_string(r["id"]),
      impact: r["impact"],
      help: r["help"],
      helpUrl: r["helpUrl"],
      node_count: count,
      nodes:
        nodes
        |> Enum.take(@audit_nodes)
        |> Enum.map(fn n ->
          %{
            target: n["target"],
            html: truncate(n["html"], @audit_html),
            failureSummary: truncate(n["failureSummary"], 1_000)
          }
        end)
    }
  end

  defp truncate(text, max) when is_binary(text) do
    if String.length(text) > max, do: String.slice(text, 0, max - 1) <> "…", else: text
  end

  defp truncate(_text, _max), do: nil

  @doc "The current capture against the accepted baseline."
  def compare(args) do
    with {:ok, shot, meta} <- capture_cell(args),
         {:ok, baseline, path} <- Visual.read_baseline(meta.component, meta.story, meta.cell),
         {:ok, diff} <- Visual.compare(shot.png, baseline, tolerance: args[:tolerance] || 0) do
      info =
        meta
        |> Map.merge(Map.drop(diff, [:diff_png]))
        |> Map.put(:baseline, Path.relative_to(path, Pyro.Studio.library_path()))
        |> Map.put(:console_errors, console_errors(shot))
        |> Map.put(:capture, capture_details(shot))
        |> with_notes(args)

      {:ok, [{:image, diff.diff_png}, {:json, info}]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  @doc "Stores the current capture as the baseline."
  def accept_baseline(args) do
    with {:ok, shot, meta} <- capture_cell(args),
         {:ok, path} <- Visual.accept(meta.component, meta.story, meta.cell, shot.png) do
      rel = Path.relative_to(path, Pyro.Studio.library_path())
      {:ok, [{:json, Map.merge(meta, %{path: rel, width: shot.width, height: shot.height})}]}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  defp capture_cell(args) do
    with {:ok, params, meta} <- cell_target(args),
         {:ok, shot} <- Capture.request(:screenshot, params) do
      {:ok, shot, meta}
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  defp capture_story(c, story, args) do
    Enum.reduce_while(story["cells"] || [], {:ok, []}, fn cell, {:ok, acc} ->
      args = Map.merge(args, %{component: c["name"], story: story["name"], cell: cell["id"]})

      case capture_cell(args) do
        {:ok, shot, _meta} -> {:cont, {:ok, acc ++ [{cell, shot}]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp cell_target(args) do
    stories = Library.stories()

    case Library.lookup(stories, args[:component] || "", args[:story], args[:cell]) do
      {:ok, c, story, cell} ->
        meta = %{
          component: c["name"],
          story: story["name"],
          cell: cell["id"],
          theme: args[:theme] || cell["theme"] || stories["default_theme"],
          modes: Library.valid_modes(stories, args[:modes]),
          state: args[:state] || cell["state"] || "rest",
          part: args[:part]
        }

        {:ok, target_params(c, meta, args), Map.put(meta, :url, preview_url(meta))}

      {:error, {:not_found, what}} ->
        {:error, "#{what} not found: #{inspect(Map.take(args, [:component, :story, :cell]))}"}
    end
  end

  defp target_params(c, meta, args) do
    src =
      Pyro.Studio.preview_path(
        meta.component,
        meta.story,
        meta.cell,
        [theme: meta.theme] ++
          Enum.sort(meta.modes) ++ [capture: System.unique_integer([:positive])]
      )

    Map.merge(meta, %{
      tag: c["tag"],
      src: src,
      crop: crop(args[:crop], args[:part]),
      padding: 16,
      width: args[:width] || 800,
      scale: scale(args[:scale]),
      parts: args[:parts],
      properties: args[:properties]
    })
  end

  defp preview_url(meta) do
    Pyro.Studio.studio_url() <>
      Pyro.Studio.preview_path(
        meta.component,
        meta.story,
        meta.cell,
        [theme: meta.theme] ++ Enum.sort(meta.modes)
      )
  end

  defp crop("part", part) when part not in [nil, false], do: "part"
  defp crop(_crop, _part), do: "host"

  defp scale("native"), do: "native"
  defp scale(_scale), do: "1x"

  defp capture_meta(shot) do
    %{
      width: shot.width,
      height: shot.height,
      console_errors: console_errors(shot),
      capture: capture_details(shot)
    }
  end

  defp console_errors(shot), do: List.wrap(shot.meta["console_errors"])

  # What the browser used: crop method (element, region or canvas), device pixel ratio,
  # output scale and the source rectangle in frame pixels.
  defp capture_details(shot), do: Map.drop(shot.meta, ["console_errors"])

  @doc """
  Adds notes for options that native capture cannot honour.
  The browser cannot emulate media features such as reduced motion or forced colors.
  """
  def with_notes(map, args) do
    notes =
      [
        args[:reduced_motion] == true &&
          "unsupported: reduced_motion. Native capture cannot emulate prefers-reduced-motion; " <>
            "the capture uses the browser's real setting.",
        args[:forced_colors] == true &&
          "unsupported: forced_colors. Native capture cannot emulate forced-colors; " <>
            "the capture uses the browser's real setting."
      ]
      |> Enum.filter(& &1)

    if notes == [], do: map, else: Map.put(map, :notes, notes)
  end

  # Write tools

  @doc """
  Replaces a component's source file and runs validate.
  Takes `component` (name, tag or module) or `path`, plus `source` and optional `then`.
  """
  def write_component(args) do
    with {:ok, path} <- source_path(args),
         {:ok, written} <- Source.write(path, args[:source] || "") do
      after_write(written, args, ["validate"])
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  @doc """
  Applies a structured edit to a component's `component do ... end` block.
  Supported `op`s: `add_prop` (name, type, opts) and `set_component_option` (key, value or code).
  """
  def edit_component(args) do
    with {:ok, path} <- source_path(args),
         {:ok, absolute, _rel} <- Source.resolve_writable(path),
         {:ok, source} <- File.read(absolute),
         {:ok, edited} <- apply_edit(source, args),
         {:ok, written} <- Source.write(path, edited) do
      after_write(written, args, [])
    else
      {:error, reason} -> {:error, format_error(reason)}
    end
  end

  defp apply_edit(source, %{op: "add_prop"} = args) do
    Edit.add_prop(source, args[:name], args[:type] || "string", args[:opts] || %{})
  end

  defp apply_edit(source, %{op: "set_component_option"} = args) do
    Edit.set_component_option(source, args[:key], args[:value], code: args[:code])
  end

  defp apply_edit(_source, args), do: {:error, {:unknown_op, args[:op]}}

  defp source_path(%{path: path}) when is_binary(path) and path != "", do: {:ok, path}

  defp source_path(args) do
    with {:ok, c} <- fetch_component(args[:component]) do
      case c["source"] do
        source when is_binary(source) -> {:ok, source}
        _ -> {:error, "component #{c["name"]} has no source path in stories.json"}
      end
    end
  end

  defp after_write(written, args, always) do
    steps = Enum.uniq(always ++ List.wrap(args[:then] || ["validate"]))
    diff = if written.diff == "", do: "No changes.", else: written.diff

    contents = [{:text, "Wrote #{written.path}\n\n```diff\n#{diff}```"}]

    contents =
      if "validate" in steps,
        do: contents ++ validation_contents(Generator.run()),
        else: contents

    contents =
      if "screenshot" in steps do
        shot_args =
          Map.take(args, [
            :component,
            :story,
            :cell,
            :theme,
            :modes,
            :state,
            :part,
            :width,
            :scale
          ])

        shot_args =
          Map.put_new_lazy(shot_args, :component, fn -> component_for_source(written.path) end)

        case screenshot(shot_args) do
          {:ok, shot_contents} -> contents ++ shot_contents
          {:error, message} -> contents ++ [{:text, "Screenshot failed: #{message}"}]
        end
      else
        contents
      end

    {:ok, contents}
  end

  defp component_for_source(path) do
    Library.stories()["components"]
    |> Enum.find_value(&(&1["source"] == path && &1["name"]))
  end

  # Resources and prompts

  @doc "The resource URI of a component's documentation."
  def resource_uri(component), do: "pyro://components/#{component["name"]}"

  @doc "Reads a component documentation resource."
  def read_resource("pyro://components/" <> name) do
    with {:ok, c} <- fetch_component(name) do
      {:ok, component_doc(c)}
    end
  end

  def read_resource(@guidelines_uri) do
    path = Pyro.Studio.dist_path("design/guidelines.md")

    case File.read(path) do
      {:ok, text} -> {:ok, text}
      {:error, _} -> {:error, "#{path} not found. Run validate first."}
    end
  end

  def read_resource(uri), do: {:error, "unknown resource #{uri}"}

  @doc "The URI of the design guidelines resource, with the contrast report."
  def guidelines_uri, do: @guidelines_uri

  @doc "A component's description and guide as Markdown."
  def component_doc(c) do
    """
    # <#{c["tag"]}>

    #{c["description"] || "No description."}

    #{c["guide"] || ""}
    """
    |> String.trim_trailing()
    |> Kernel.<>("\n")
  end

  @doc "The text of the `review_component` prompt."
  def review_prompt(args) do
    with {:ok, c} <- fetch_component(args[:component]) do
      story = args[:story] || c["stories"] |> List.first() |> then(&(&1 && &1["name"]))
      diagnostics = Generator.latest() |> Generator.diagnostics_for(c)

      diag_text =
        case diagnostics do
          [] ->
            "The last generator run reported no diagnostics for it."

          ds ->
            "The last generator run reported:\n\n" <> Enum.map_join(ds, "\n\n", & &1["message"])
        end

      {:ok,
       """
       Review the Pyro component `#{c["name"]}` (`<#{c["tag"]}>`, #{c["module"]}, source #{c["source"]}).

       Do not edit anything yet. First:

       1. Call `get_component` with component "#{c["name"]}" to read the DSL source and the IR summary.
       2. Call `contact_sheet` with component "#{c["name"]}" and story "#{story}" to see every cell of the matrix.
       3. Call `compare` for the cells that have baselines, to find visual regressions.
       4. Call `snapshot` when you need to check structure or a single CSS value, which is cheaper than an image.
       5. Call `a11y_audit` with component "#{c["name"]}" and all: true to find accessibility violations.

       Then report problems you found: layout, contrast, states that look the same, themes that break,
       console errors, and anything that does not match the description and guide below.
       Propose edits, and wait for approval before you call `edit_component` or `write_component`.

       #{diag_text}

       ## Documentation

       #{component_doc(c)}
       """}
    end
  end

  @doc """
  Runs the generated tests of one component (`Pyro.Studio.Tests`) and
  returns whether they passed, with the end of the output.
  """
  def run_tests(args) do
    with {:ok, c} <- fetch_component(args[:component]),
         {:ok, files} <- test_files(c),
         {:ok, result} <- Tests.run(files) do
      summary = %{
        component: c["name"],
        passed: result.passed?,
        exit_status: result.status,
        app: Tests.app_path(),
        files: files
      }

      {:ok, [{:json, summary}, {:text, result.output}]}
    end
  end

  defp test_files(c) do
    case Tests.files(c["name"]) do
      [] ->
        {:error,
         "#{c["name"]} has no generated tests in #{Pyro.Studio.dist_path()}. Run validate first."}

      files ->
        {:ok, files}
    end
  end

  @doc """
  The text of the `ste_review` prompt: check the documentation of a
  component against the Simplified Technical English rules that `Pyro.STE`
  checks, and the ones that only a reader can check.
  """
  def ste_review_prompt(args) do
    with {:ok, c} <- fetch_component(args[:component]) do
      {:ok,
       """
       Review the documentation of the Pyro component `#{c["name"]}` (`<#{c["tag"]}>`, source #{c["source"]})
       for ASD-STE100 Simplified Technical English.

       Call `get_component` with component "#{c["name"]}" to read the description, the guide and the `doc`
       of every prop, event, slot, part and custom property. Check each text against these rules:

       - A procedural sentence has at most 20 words, a descriptive sentence at most 25. Backticked code
         counts as one word.
       - A sentence has one instruction. Do not join two commands with "and" or "then".
       - A paragraph has at most six sentences. Lists are exempt.
       - Use the active voice. Do not make noun clusters of more than three words.
       - Use one word for one meaning, and the term from the glossary (`documentation/glossary.md`).
       - Do not use: #{Enum.join(avoid_words(), ", ")}.
       - Write for the reader who uses the component: say what it does and when to use it, not how
         Pyro builds it.

       Report each problem with the text and a rewrite. Wait for approval, then make the edits with
       `edit_component` and call `validate`: the generator rejects a guide that names a prop, slot,
       event, part, variant or intent that the component does not have.

       ## Documentation

       #{component_doc(c)}
       """}
    end
  end

  # The words that `Pyro.STE` flags, kept in step with `Pyro.STE.avoid/0`.
  defp avoid_words,
    do:
      ~w(utilize leverage facilitate simply just easily obviously basically whilst commence terminate) ++
        ["in order to", "prior to", "subsequent to"]

  # Annotations

  @doc "One annotation's full context, plus its image when it has one."
  def get_annotation(args) do
    with {:ok, a} <- fetch_annotation(args[:id]) do
      image =
        case annotations(fn -> Annotations.image(a.id) end) do
          {:ok, png} -> [{:image, png}]
          _ -> []
        end

      note =
        if image == [],
          do: "No image: capture was off when the developer annotated.",
          else: "The image is the selection plus 8 px, at 1x."

      {:ok, [{:json, Annotation.to_map(a)}, {:text, note}] ++ image}
    end
  end

  @doc "Annotations, newest first, optionally for one component and one status."
  def list_annotations(args) do
    status = args[:status] && to_string(args[:status])

    if status && status not in Enum.map(Annotation.statuses(), &Atom.to_string/1) do
      {:error, "status must be one of pending, acknowledged, resolved, dismissed"}
    else
      with {:ok, list} <-
             annotations(fn -> Annotations.list(component: args[:component], status: status) end) do
        {:ok,
         [
           {:json,
            Enum.map(list, fn a ->
              %{
                id: a.id,
                number: a.number,
                status: a.status,
                component: a.component,
                story: a.story,
                cell: a.cell,
                comment: a.comment,
                kind: a.kind,
                elements: Enum.map(a.elements, & &1["path"]),
                image: not is_nil(a.image),
                replies: length(a.thread),
                inserted_at: a.inserted_at
              }
            end)}
         ]}
      end
    end
  end

  @doc "Resolves an open annotation with a summary of the change."
  def resolve_annotation(args), do: close_annotation(args, :summary, &Annotations.resolve/3)

  @doc "Dismisses an open annotation with a reason."
  def dismiss_annotation(args), do: close_annotation(args, :reason, &Annotations.dismiss/3)

  @doc "The last run of the browser specs, which `mix test` in pyro_studio writes."
  def spec_results(args) do
    case Specs.latest() do
      :none ->
        {:error,
         "No spec results yet. Run `mix test test/pyro_studio/specs` in pyro_studio: it runs " <>
           "the browser specs headless and writes #{Specs.path()}."}

      {:ok, run} ->
        results = run["results"]
        failed = Enum.filter(results, &(&1["status"] == "fail"))

        {:ok,
         [
           {:json,
            %{
              browser: run["browser"],
              at: run["at"],
              passed: length(results) - length(failed),
              failed: length(failed),
              results: if(args[:failures_only] == true, do: failed, else: results)
            }}
         ]}
    end
  end

  defp close_annotation(args, key, fun) do
    with {:ok, a} <- fetch_annotation(args[:id]),
         {:ok, text} <- required_text(args, key),
         {:ok, a} <- annotations(fn -> fun.(a.id, text, :agent) end) do
      {:ok, [{:text, "Annotation ##{a.number} is now #{a.status}."}]}
    else
      {:error, {:invalid_transition, status, _}} ->
        {:error, "The annotation is #{status}; only pending or acknowledged ones can change."}

      {:error, _} = error ->
        error
    end
  end

  defp required_text(args, key) do
    case args[key] && String.trim(to_string(args[key])) do
      text when is_binary(text) and text != "" -> {:ok, text}
      _ -> {:error, "missing argument: #{key}"}
    end
  end

  defp fetch_annotation(nil), do: {:error, "missing argument: id"}

  defp fetch_annotation(id) do
    case annotations(fn -> Annotations.get(to_string(id)) end) do
      %Annotation{} = a -> {:ok, a}
      {:error, _} = error -> error
      nil -> {:error, "annotation not found: #{id}"}
    end
  end

  defp annotations(fun) do
    case fun.() do
      list when is_list(list) -> {:ok, list}
      other -> other
    end
  catch
    :exit, _ ->
      {:error,
       "Annotations live in the Studio server. Connect to #{Pyro.Studio.studio_url()}/mcp."}
  end

  # Helpers

  defp fetch_component(nil), do: {:error, "missing argument: component"}

  defp fetch_component(key) do
    case Library.component(Library.stories(), to_string(key)) do
      nil -> {:error, "component not found: #{key}"}
      c -> {:ok, c}
    end
  end

  defp fetch_story(c, name) do
    case Library.story(c, name) do
      nil -> {:error, "story not found: #{name || "(first)"}"}
      s -> {:ok, s}
    end
  end

  @doc "Turns an error term into a readable message."
  def format_error(message) when is_binary(message), do: message

  def format_error(:no_capture_agent),
    do:
      "No Studio page is open, so nothing can capture. " <>
        "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture."

  def format_error(:capture_not_enabled),
    do:
      "Studio is open, but screen capture is off. " <>
        "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture, then share that tab."

  def format_error(:capture_ended),
    do:
      "Screen sharing of the Studio tab has stopped. " <>
        "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture again."

  def format_error({:capture_timeout, ms}),
    do:
      "The Studio page did not answer within #{ms} ms. " <>
        "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture; " <>
        "check the capture status in the header."

  def format_error(:agent_gone),
    do:
      "The Studio page closed during the capture. " <>
        "Open Studio at #{Pyro.Studio.studio_url()} and click Enable capture."

  def format_error({:capture_failed, message}), do: "Capture failed in the browser: #{message}"

  def format_error(:capture_not_started), do: "The capture service is not running."

  def format_error(:stdio_capture),
    do:
      "The stdio MCP server cannot capture: the Studio page talks to the Studio server only. " <>
        "Connect your MCP client to #{Pyro.Studio.studio_url()}/mcp (streamable HTTP) " <>
        "for screenshot, contact_sheet, snapshot, a11y_audit, compare and accept_baseline."

  def format_error({:no_baseline, path}),
    do: "No baseline at #{path}. Call accept_baseline first."

  def format_error({:outside_library_lib, path}),
    do: "Refused: #{path} is outside the library's lib directory."

  def format_error({:symlink_escape, path}),
    do: "Refused: #{path} resolves outside the library's lib directory."

  def format_error({:not_an_elixir_source, path}), do: "Refused: #{path} is not an .ex file."
  def format_error(:component_block_not_found), do: "No `component do ... end` block found."
  def format_error(other), do: inspect(other)
end
