defmodule Pyro.Manifest do
  @moduledoc """
  The components manifest: the contract of each component of a library
  (its props, slots and events) as JSON, which the generated packages ship
  (`live/priv/components.json` and `solid/components.json`). An app that
  type-checks its own templates against a generated library, without the
  library's Spark modules, reads it back as `%Pyro.IR.Component{}` structs:

      manifest = Pyro.Manifest.load!(:pyro_components_live)
      env = Pyro.Template.Types.standalone_env(component: Pyro.Manifest.resolver(manifest))

  A component read from the manifest has its contract (`props`, `slots`,
  `events`, `native_root`, `root_class`) and no template, fragments or
  helpers; `pushed_events` lists the events that its LiveView render pushes
  with a detail (`Pyro.Template.Types.pushed_events/1`).

  ## Format

  `{"version": 1, "library": "Pyro.Components", "components": [...]}`, each
  component `{"name", "module", "live", "solid", "root_class",
  "native_root", "description", "props", "slots", "events",
  "pushed_events", "open_map", "collections", "keys", "list_values",
  "navigation", "lanes", "ranges", "measures", "editable"}`. `"keys"` lists every key
  that the component takes while the focus is in it, `{"keys", "help",
  "component"}` (`Pyro.IR.Component`'s `keys`), which the check of the
  commands reads (`Pyro.Keys.Extension`). Each prop has its `"reads"`: the field
  paths that the component reads of it (`[["recipe", "name"]]`,
  `Pyro.Component.Info.reads/2`). A type is a string (`"string"`,
  `"boolean"`, ...), or `{"enum": [...]}`, `{"list": type}`, `{"map":
  [[key, type], ...]}` or `{"optional": type}`.

  A manifest of several libraries resolves components by short name with
  `resolver/1` on a list of manifests (see there).
  """

  alias Pyro.IR
  alias Pyro.IR.Names
  alias Pyro.Template.Types

  @version 1

  defstruct library: nil, components: []

  @doc "The version of the manifest's format."
  def version, do: @version

  @doc "The manifest of a library, as JSON (iodata)."
  def json(%IR.Library{} = lib) do
    %{
      "version" => @version,
      "library" => inspect(lib.module),
      "components" => Enum.map(lib.components, &component_json(lib, &1))
    }
    |> Jason.encode_to_iodata!(pretty: true)
    |> then(&[&1, "\n"])
  end

  defp component_json(lib, %IR.Component{} = c) do
    %{
      "name" => Atom.to_string(c.name),
      "module" => inspect(c.module),
      "live" => inspect(Pyro.Frameworks.LiveView.module(lib, c)),
      "solid" => Names.pascal(c.name),
      "root_class" => c.root_class,
      "native_root" => c.native_root,
      "description" => c.description,
      "props" => Enum.map(c.props, &prop_json(&1, c)),
      "slots" => Enum.map(c.slots, &slot_json/1),
      "events" => Enum.map(c.events, &event_json/1),
      "pushed_events" => c |> Types.pushed_events() |> Enum.uniq() |> Enum.map(&Atom.to_string/1),
      "open_map" => encode_type(c.open_map),
      "collections" => Enum.map(c.collections, &collection_json/1),
      "keys" => Enum.map(c.keys, &keys_json/1)
    }
    |> Map.merge(declarations_json(c))
  end

  defp prop_json(p, c) do
    %{
      "name" => Atom.to_string(p.name),
      "type" => encode_type(p.type),
      "required" => p.required,
      "default" => encode_value(p.default),
      "doc" => p.doc,
      "reads" => c.prop_reads |> Map.get(p.name, []) |> encode_paths()
    }
  end

  defp slot_json(s) do
    %{
      "name" => Atom.to_string(s.name),
      "required" => s.required,
      "arg" => encode_type(s.arg),
      "entry" => s.entry && encode_fields(s.entry),
      "member" => s.member && inspect(s.member),
      "doc" => s.doc
    }
  end

  defp event_json(e) do
    %{
      "name" => Atom.to_string(e.name),
      "native" => e.native,
      "detail" => encode_fields(e.detail),
      "from_parent" => e.from_parent,
      "doc" => e.doc
    }
  end

  defp collection_json(col) do
    %{
      "name" => Atom.to_string(col.name),
      "key" => name(col.key),
      "item" => encode_type(col.item),
      "item_slots" => Enum.map(col.item_slots, &Atom.to_string/1),
      "open" => col.open,
      "whole" => col.whole
    }
  end

  # What template extensions fill (`list_value`, `navigation`, `lanes`,
  # `range` and `measure`).
  defp declarations_json(c) do
    %{
      "list_values" => Enum.map(c.list_values, &list_value_json/1),
      "navigation" => navigation_json(c.navigation),
      "lanes" =>
        for(
          l <- c.lanes,
          do: %{
            "name" => name(l.name),
            "event" => name(l.event),
            "rows" => name(l.rows),
            "add_row" => name(l.add_row),
            "row_search" => name(l.row_search),
            "row_options" => name(l.row_options),
            "add_lane" => name(l.add_lane),
            "rename_lane" => name(l.rename_lane),
            "cancel_rename" => name(l.cancel_rename),
            "move_lane" => name(l.move_lane),
            "lane_menu" => name(l.lane_menu),
            "load_more" => name(l.load_more)
          }
        ),
      "ranges" =>
        for(
          r <- c.ranges,
          do: %{
            "name" => name(r.name),
            "event" => name(r.event),
            "period" => name(r.period),
            "date" => name(r.date),
            "presence" => presence_json(r.presence)
          }
        ),
      "measures" => for(m <- c.measures, do: %{"name" => name(m.name), "by" => name(m.by)}),
      "editable" => editable_json(c.editable)
    }
  end

  @editable_keys [:name, :edit, :save, :cancel, :busy, :errors, :notice, :reload]
  @edit_presence_keys [:prop, :editors, :start, :stop]

  defp editable_json(nil), do: nil

  defp editable_json(e) do
    @editable_keys
    |> Map.new(&{Atom.to_string(&1), name(Map.fetch!(e, &1))})
    |> Map.put(
      "presence",
      e.presence && Map.new(@edit_presence_keys, &{Atom.to_string(&1), name(e.presence[&1])})
    )
  end

  defp editable(%{} = e) do
    fields = Map.new(@editable_keys, &{&1, atom(e[Atom.to_string(&1)])})

    struct(
      IR.Editable,
      Map.put(
        fields,
        :presence,
        e["presence"] &&
          Map.new(@edit_presence_keys, &{&1, atom(e["presence"][Atom.to_string(&1)])})
      )
    )
  end

  defp editable(_), do: nil

  defp list_value_json(l) do
    %{
      "name" => name(l.name),
      "prop" => name(l.prop),
      "slot" => name(l.slot),
      "fields" => Enum.map(l.fields, &Atom.to_string/1),
      "event" => name(l.event),
      "events" => Enum.map(l.events, &Atom.to_string/1),
      "size" => name(l.size),
      "total" => name(l.total),
      "doc" => l.doc
    }
  end

  @presence_keys [:prop, :move, :moving, :drops, :pick_up, :put_down, :drop_target, :label]

  defp presence_json(nil), do: nil

  defp presence_json(p),
    do: Map.new(@presence_keys, &{Atom.to_string(&1), name(Map.get(p, &1))})

  defp presence(%{} = p), do: Map.new(@presence_keys, &{&1, atom(p[Atom.to_string(&1)])})
  defp presence(_), do: nil

  defp navigation_json(nil), do: nil
  defp navigation_json(n), do: %{"prop" => name(n.prop), "event" => name(n.event)}

  defp name(nil), do: nil
  defp name(atom), do: Atom.to_string(atom)

  defp keys_json(k),
    do: %{"keys" => k.keys, "help" => k.help, "component" => inspect(k.component)}

  defp encode_paths(paths), do: Enum.map(paths, fn path -> Enum.map(path, &Atom.to_string/1) end)

  defp encode_type(nil), do: nil
  defp encode_type(t) when is_atom(t), do: Atom.to_string(t)
  defp encode_type({:enum, values}), do: %{"enum" => Enum.map(values, &Atom.to_string/1)}
  defp encode_type({:list, t}), do: %{"list" => encode_type(t)}
  defp encode_type({:optional, t}), do: %{"optional" => encode_type(t)}
  defp encode_type({:map, fields}), do: %{"map" => encode_fields(fields)}
  defp encode_type({:map, fields, _opts}), do: %{"map" => encode_fields(fields)}

  defp encode_fields(fields),
    do: Enum.map(fields, fn {k, t} -> [Atom.to_string(k), encode_type(t)] end)

  defp encode_value(v) when is_boolean(v) or is_nil(v), do: v
  defp encode_value(v) when is_atom(v), do: Atom.to_string(v)
  defp encode_value(l) when is_list(l), do: Enum.map(l, &encode_value/1)

  defp encode_value(%{} = m) when not is_struct(m),
    do: Map.new(m, fn {k, v} -> {to_string(k), encode_value(v)} end)

  defp encode_value(v), do: v

  # Reading ------------------------------------------------------------------------

  @doc """
  Reads a manifest: a path to its JSON, or the OTP app of a generated
  LiveView package (its `priv/components.json`). Raises when it cannot.
  """
  def load!(app) when is_atom(app), do: load!(Application.app_dir(app, "priv/components.json"))
  def load!(path) when is_binary(path), do: path |> File.read!() |> decode!()

  @doc "Decodes the JSON of a manifest to `%Pyro.Manifest{}`, with `%Pyro.IR.Component{}` structs."
  def decode!(json) do
    case Jason.decode!(json) do
      %{"version" => @version, "components" => components} = m ->
        %__MODULE__{
          library: m["library"] && Module.concat([m["library"]]),
          components: Enum.map(components, &component/1)
        }

      %{"version" => v} ->
        raise ArgumentError,
              "the components manifest has version #{inspect(v)}; this Pyro reads version #{@version}. Regenerate the library."
    end
  end

  @doc """
  A function from a module to its component, for the `:component` of
  `Pyro.Template.Types.standalone_env/1`. A template names a component by
  its module (`Pyro.Components.Badge`) or by its last segment (`<Badge>`
  in a module that does not alias it); a module that is not a component
  of the manifest gives nil.
  """
  def resolver(%__MODULE__{} = manifest), do: resolver([manifest])

  # Several manifests (an app's libraries): a module is the key, so two
  # libraries' `Badge`s never clash; a short name that more than one
  # library has raises, asking for the module.
  def resolver(manifests) when is_list(manifests) do
    components = Enum.flat_map(manifests, & &1.components)
    by_module = Map.new(components, &{&1.module, &1})
    by_short = Enum.group_by(components, &short(&1.module))

    fn module ->
      case Map.fetch(by_module, module) do
        {:ok, c} -> c
        :error -> by_short |> Map.get(short(module), []) |> unique_short!(module)
      end
    end
  end

  defp unique_short!([one], _module), do: one
  defp unique_short!([], _module), do: nil

  defp unique_short!(many, module) do
    raise ArgumentError,
          "<#{short(module)}> is a component of more than one library (#{Enum.map_join(many, ", ", &inspect(&1.module))}); write its module, such as <#{inspect(hd(many).module)}>."
  end

  @doc "The component of the manifest named `name` (`:badge`), or nil."
  def component(%__MODULE__{components: components}, name),
    do: Enum.find(components, &(&1.name == name))

  defp short(module) when is_atom(module), do: module |> Module.split() |> List.last()

  defp component(c) do
    %IR.Component{
      module: Module.concat([c["module"]]),
      name: String.to_atom(c["name"]),
      root_class: c["root_class"],
      native_root: c["native_root"] == true,
      description: c["description"],
      props: Enum.map(c["props"], &prop/1),
      prop_reads: prop_reads(c["props"]),
      open_map: decode_type(c["open_map"]),
      collections: Enum.map(c["collections"] || [], &collection/1),
      slots: Enum.map(c["slots"], &slot/1),
      events: Enum.map(c["events"], &event/1),
      pushed_events: Enum.map(c["pushed_events"] || [], &String.to_atom/1),
      keys:
        for k <- c["keys"] || [] do
          %{keys: k["keys"], help: k["help"], component: Module.concat([k["component"]])}
        end
    }
    |> Map.merge(declarations(c))
  end

  defp prop_reads(props) do
    for p <- props, (p["reads"] || []) != [], into: %{} do
      {String.to_atom(p["name"]), Enum.map(p["reads"], &atoms/1)}
    end
  end

  defp declarations(c) do
    %{
      list_values: Enum.map(c["list_values"] || [], &list_value/1),
      navigation: navigation(c["navigation"]),
      lanes:
        for(
          l <- c["lanes"] || [],
          do: %IR.Lanes{
            name: atom(l["name"]),
            event: atom(l["event"]),
            rows: atom(l["rows"]),
            add_row: atom(l["add_row"]),
            row_search: atom(l["row_search"]),
            row_options: atom(l["row_options"]),
            add_lane: atom(l["add_lane"]),
            rename_lane: atom(l["rename_lane"]),
            cancel_rename: atom(l["cancel_rename"]),
            move_lane: atom(l["move_lane"]),
            lane_menu: atom(l["lane_menu"]),
            load_more: atom(l["load_more"])
          }
        ),
      ranges:
        for(
          r <- c["ranges"] || [],
          do: %IR.Range{
            name: atom(r["name"]),
            event: atom(r["event"]),
            period: atom(r["period"]),
            date: atom(r["date"]),
            presence: presence(r["presence"])
          }
        ),
      measures:
        for(m <- c["measures"] || [], do: %IR.Measure{name: atom(m["name"]), by: atom(m["by"])}),
      editable: editable(c["editable"])
    }
  end

  defp prop(p) do
    type = decode_type(p["type"])

    %IR.Prop{
      name: String.to_atom(p["name"]),
      type: type,
      required: p["required"] == true,
      default: revive(p["default"], type),
      doc: p["doc"]
    }
  end

  defp slot(s) do
    %IR.Slot{
      name: String.to_atom(s["name"]),
      required: s["required"] == true,
      arg: decode_type(s["arg"]),
      entry: s["entry"] && decode_fields(s["entry"]),
      member: s["member"] && Module.concat([s["member"]]),
      doc: s["doc"]
    }
  end

  defp event(e) do
    %IR.Event{
      name: String.to_atom(e["name"]),
      native: e["native"] == true,
      detail: decode_fields(e["detail"] || []),
      from_parent: e["from_parent"] == true,
      doc: e["doc"]
    }
  end

  defp collection(col) do
    %IR.Collection{
      name: String.to_atom(col["name"]),
      key: atom(col["key"]),
      item: decode_type(col["item"]),
      item_slots: atoms(col["item_slots"] || []),
      open: col["open"] != false,
      whole: col["whole"] == true
    }
  end

  defp list_value(l) do
    %IR.ListValue{
      name: String.to_atom(l["name"]),
      prop: atom(l["prop"]),
      slot: atom(l["slot"]),
      fields: atoms(l["fields"] || []),
      event: atom(l["event"]),
      events: atoms(l["events"] || []),
      size: atom(l["size"]),
      total: atom(l["total"]),
      doc: l["doc"]
    }
  end

  defp navigation(nil), do: nil

  defp navigation(n),
    do: %IR.Navigation{prop: atom(n["prop"]), event: atom(n["event"])}

  defp atom(nil), do: nil
  defp atom(s), do: String.to_atom(s)
  defp atoms(list), do: Enum.map(list, &String.to_atom/1)

  defp decode_type(nil), do: nil
  defp decode_type(t) when is_binary(t), do: String.to_atom(t)
  defp decode_type(%{"enum" => values}), do: {:enum, Enum.map(values, &String.to_atom/1)}
  defp decode_type(%{"list" => t}), do: {:list, decode_type(t)}
  defp decode_type(%{"optional" => t}), do: {:optional, decode_type(t)}
  defp decode_type(%{"map" => fields}), do: {:map, decode_fields(fields)}

  defp decode_fields(fields),
    do: Enum.map(fields, fn [k, t] -> {String.to_atom(k), decode_type(t)} end)

  # A default as the IR holds it: an enum value is an atom.
  defp revive(nil, _type), do: nil
  defp revive(v, {:optional, t}), do: revive(v, t)
  defp revive(v, {:enum, _}) when is_binary(v), do: String.to_atom(v)
  defp revive(l, {:list, t}) when is_list(l), do: Enum.map(l, &revive(&1, t))

  defp revive(%{} = m, {:map, fields}) do
    Map.new(m, fn {k, v} ->
      key = String.to_atom(k)
      {key, revive(v, Keyword.get(fields, key))}
    end)
  end

  defp revive(v, _type), do: v
end
