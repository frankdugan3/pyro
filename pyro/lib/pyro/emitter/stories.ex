defmodule Pyro.Emitter.Stories do
  @moduledoc """
  Emits `stories.json` for Pyro Studio and the MCP server.

  Studio does not compile the component library, so this file carries what
  it needs: the components with their props, slots and parts, their stories
  and the cells of each story, and the conformance expectations. The
  previews render a cell in each target from its `props` and `slots`, and
  the browser checks read `expect` (on a story) and `expectations` (the
  edge cases of `conformance`). A cell's `frame` (`"ul"`, or null) is the
  element that the previews render around the component.

  Slot content is a string, or a list of strings and
  `%{"component", "props", "slots"}` maps. A check is
  `%{"kind", ...}`: see `Pyro.IR.Check`.
  """

  @behaviour Pyro.Emitter

  alias Pyro.IR
  alias Pyro.IR.{Design, Names}

  @impl true
  def emit(%IR.Library{} = lib, opts) do
    [{"stories.json", Jason.encode_to_iodata!(stories(lib, opts), pretty: true)}]
  end

  @doc "Builds the stories document."
  def stories(%IR.Library{} = lib, opts \\ []) do
    root = Keyword.get(opts, :root, File.cwd!())
    default = Design.default_theme(lib.design)

    %{
      "prefix" => lib.prefix,
      "themes" => Enum.map(lib.design.themes, &Atom.to_string(&1.name)),
      "default_theme" => Atom.to_string(default.name),
      "default_locale" => lib.default_locale,
      # The module that puts the page's locale and zone (`Pyro.Locale`).
      "live_locale" =>
        if(Pyro.Frameworks.LiveView in lib.frameworks and Pyro.Messages.any?(lib),
          do: inspect(Module.concat([lib.module, Live, Locale]))
        ),
      "modes" => modes(lib.design),
      "components" =>
        Enum.map(lib.components, fn c ->
          %{
            "name" => Atom.to_string(c.name),
            "module" => inspect(c.module),
            "tag" => c.root_class,
            "root_class" => c.root_class,
            "targets" => targets(lib, c),
            "uses_id" => c.uses_id,
            "root_tags" => c.root_tags,
            "source" => c.file && Path.relative_to(c.file, root),
            "description" => c.description,
            "guide" => c.guide,
            "parts" => Enum.map(c.parts, &Names.kebab(&1.name)),
            "props" => Enum.map(c.props, &prop/1),
            "slots" => Enum.map(c.slots, &Atom.to_string(&1.name)),
            # A family root's member slots: entries in LiveView, children in Solid.
            "member_slots" => for(%{member: m} = s <- c.slots, m, do: Atom.to_string(s.name)),
            "events" => Enum.map(c.events, &Atom.to_string(&1.name)),
            "stories" => Enum.map(c.stories, &story(&1, default, c.slots)),
            "expectations" => Enum.map(c.expectations, &expectation(&1, c.slots)),
            "behaviors" =>
              Enum.map(
                c.behaviors,
                &%{
                  "name" => &1.name,
                  "story" => Atom.to_string(&1.story),
                  "viewport" => viewport(&1[:viewport]),
                  "steps" => &1.steps
                }
              ),
            "helpers" => helpers(c)
          }
        end)
    }
  end

  # A behavior's page size, `{width, height}` in CSS pixels, or nil.
  defp viewport({width, height}), do: %{"width" => width, "height" => height}
  defp viewport(nil), do: nil

  # The runtime modes of the design (density, contrast, ...): the attribute
  # that forces a value on `<html>`, the values and the default. The default
  # value (`"system"` for a mode with a media query) means no attribute.
  defp modes(design) do
    for %{name: name} = pref <- Design.preferences(design), name != "theme" do
      %{
        "name" => name,
        "attribute" => pref.attribute,
        "values" => pref.values,
        "default" => pref.default
      }
    end
  end

  # The public helpers with examples, for the browser test that runs them
  # in the Solid package: the file of the helpers (`avatar`), the
  # TypeScript name, and `{args, result}` pairs.
  defp helpers(c) do
    for h <- c.helpers, not h.private?, h.examples != [] do
      %{
        "name" => Atom.to_string(h.name),
        "file" => Names.kebab(c.name),
        "ts" => Names.camel(h.name),
        "examples" =>
          Enum.map(h.examples, fn {args, result} -> %{"args" => args, "result" => result} end)
      }
    end
  end

  # How each target of the library names the component: the LiveView
  # function component and the Solid component, so Studio renders it.
  defp targets(lib, c) do
    live =
      if Pyro.Frameworks.LiveView in lib.frameworks,
        do: %{
          "live_view" => %{
            "module" => inspect(Pyro.Frameworks.LiveView.module(lib, c)),
            "function" => Atom.to_string(c.name)
          }
        },
        else: %{}

    solid =
      if Enum.any?(lib.frameworks, &(inspect(&1) == "Pyro.Frameworks.Solid")),
        do: %{"solid" => %{"component" => Names.pascal(c.name), "file" => Names.kebab(c.name)}},
        else: %{}

    Map.merge(live, solid)
  end

  defp prop(%IR.Prop{} = p) do
    %{
      "name" => Atom.to_string(p.name),
      "type" => type(p.type),
      "default" => json(p.default),
      "required" => p.required,
      "attribute" => p.attribute
    }
  end

  defp type({:enum, values}), do: %{"enum" => Enum.map(values, &Atom.to_string/1)}
  defp type({:list, t}), do: %{"list" => type(t)}
  defp type({:optional, t}), do: %{"optional" => type(t)}

  defp type({:map, fields}),
    do: %{"map" => Map.new(fields, fn {k, v} -> {Atom.to_string(k), type(v)} end)}

  defp type(t), do: Atom.to_string(t)

  defp story(story, default_theme, slots) do
    %{
      "name" => Atom.to_string(story.name),
      "description" => story.description,
      "expect" => Enum.map(story.expect, &check/1),
      "cells" =>
        Enum.map(story.cells, fn cell ->
          %{
            "id" => cell.id,
            "label" => cell.label,
            "theme" => Atom.to_string(cell.theme || default_theme.name),
            "state" => Atom.to_string(cell.state),
            "props" => props_json(cell.props),
            "slots" => slots_json(story.slots, slots),
            "handles" => Enum.map(story.handles, &Atom.to_string/1),
            "controls" =>
              Map.new(story.controls, fn
                {e, {:drop, s, k}} ->
                  {Atom.to_string(e), %{"drop" => Atom.to_string(s), "key" => Atom.to_string(k)}}

                {e, {p, k}} ->
                  {Atom.to_string(e), [Atom.to_string(p), Atom.to_string(k)]}
              end),
            "dir" => story.dir,
            "frame" => story.frame,
            "locale" => story.locale,
            "time_zone" => story.time_zone
          }
        end)
    }
  end

  defp expectation(%IR.Expectation{} = x, slots) do
    %{
      "name" => x.name,
      "props" => props_json(x.given),
      "slots" => slots_json(x.slots, slots),
      "handles" => Enum.map(x.handles, &Atom.to_string/1),
      "checks" => Enum.map(x.checks, &check/1)
    }
  end

  @doc "A check as JSON."
  def check(%IR.Check{kind: kind, args: args}) do
    args
    |> Map.new(fn
      {:module, m} -> {"component", Pyro.Component.Info.ir(m).root_class}
      {:name, n} when is_atom(n) -> {"name", Names.kebab(n)}
      {k, v} -> {Atom.to_string(k), json(v)}
    end)
    |> Map.put("kind", Atom.to_string(kind))
  end

  defp props_json(props), do: Map.new(props, fn {k, v} -> {Atom.to_string(k), json(v)} end)

  # A slot with an argument is `{"let": content}`; `{"arg": path}` reads
  # the argument (`Pyro.IR.Story.Arg`).
  defp slots_json(slots, ir_slots) do
    Map.new(slots, fn {k, v} ->
      slot = Enum.find(ir_slots, &(&1.name == k))

      json =
        cond do
          slot && slot.entry ->
            for %IR.Story.Entry{} = entry <- List.wrap(v) do
              content = slot_json(entry.content)

              %{
                "attrs" => props_json(entry.attrs),
                "content" => if(slot.arg, do: %{"let" => content}, else: content)
              }
            end

          slot && slot.arg != nil ->
            %{"let" => slot_json(v)}

          true ->
            slot_json(v)
        end

      {Atom.to_string(k), json}
    end)
  end

  defp slot_json(content) when is_list(content) do
    Enum.map(content, fn
      %IR.Story.Child{} = child ->
        json = %{
          "component" => child.name && Atom.to_string(child.name),
          "props" => props_json(child.props),
          "slots" => slots_json(child.slots, Pyro.Component.Info.ir(child.module).slots)
        }

        # The child's events that the story handles, for its `handled?/1`.
        if child.handles == [],
          do: json,
          else: Map.put(json, "handles", Enum.map(child.handles, &Atom.to_string/1))

      %IR.Story.Arg{} = arg ->
        json(arg)

      text ->
        text
    end)
  end

  defp slot_json(text), do: text

  defp json(%IR.Story.Arg{path: path}), do: %{"arg" => Enum.map(path, &Atom.to_string/1)}
  defp json(v) when is_atom(v) and v not in [true, false, nil], do: Atom.to_string(v)

  defp json(v) when is_map(v) and not is_struct(v),
    do: Map.new(v, fn {k, val} -> {to_string(k), json(val)} end)

  defp json(v) when is_list(v), do: Enum.map(v, &json/1)
  defp json(v), do: v
end
