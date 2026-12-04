defmodule Pyro.Studio.Web.DesignForm do
  @moduledoc """
  The inputs of the design page, rendered from the specs of
  `Pyro.Studio.Design.Schema`: `field/1` renders any value with its spec,
  and calls itself for the fields of objects and the items of lists and
  maps.

  Every input sits in a small form with the value's path (JSON) in a hidden
  `path` input. Changes send `set`; the buttons send `add` and `remove` with
  `phx-value-path`. List items reorder by drag and drop on their handle, or
  Alt+Up and Alt+Down on it (the `DesignSortable` hook, which sends `move`
  with the list's path, `from` and `to`). `Pyro.Studio.Design` converts the
  inputs by the spec at the path.
  """

  use Phoenix.Component

  alias Pyro.Studio.Design
  alias Pyro.Studio.Design.Inherit
  alias Pyro.Studio.Design.Schema

  attr :spec, :map, required: true
  attr :value, :any, default: nil
  attr :path, :list, required: true
  attr :names, :map, required: true
  attr :label, :string, default: nil

  @doc "Renders the inputs of a value."
  def field(%{spec: %{type: :object}} = assigns) do
    ~H"""
    <div class="design-object" id={dom_id(@path, "object")}>
      <p :if={@spec[:doc]} class="hint">{@spec.doc}</p>
      <.field
        :for={{key, spec} <- @spec.fields}
        spec={spec}
        value={if String.starts_with?(key, "$"), do: @value, else: Schema.get(@value, [key])}
        path={@path ++ [key]}
        names={@names}
        label={spec[:label] || key}
      />
    </div>
    """
  end

  def field(%{spec: %{type: :list}} = assigns) do
    assigns = assign(assigns, items: Enum.with_index(List.wrap(assigns.value)))

    ~H"""
    <section class="design-list" id={dom_id(@path, "list")}>
      <h3 :if={@label} class="design-list-label">{@label}</h3>
      <p :if={@spec[:doc]} class="hint">{@spec.doc}</p>
      <div
        class="design-sortable"
        id={dom_id(@path, "sort")}
        phx-hook="DesignSortable"
        data-path={json(@path)}
      >
        <div
          :for={{item, i} <- @items}
          class={["design-item", scalar?(@spec.of) && "scalar", @spec[:item_style] && "themed"]}
          style={item_style(@spec[:item_style], item, @names)}
          id={dom_id(@path ++ [i], "item")}
          data-sort-item
          data-index={i}
        >
          <header class="design-item-head">
            <span
              :if={length(@items) > 1}
              class="design-drag"
              data-drag-handle
              tabindex="0"
              role="button"
              aria-label={"Reorder #{item_title(item, i)}: drag, or Alt+Up and Alt+Down"}
              title="Drag to reorder"
            >⠿</span>
            <strong :if={not scalar?(@spec.of)}>{item_title(item, i)}</strong>
            <span :if={summary(item)} class="design-item-summary">{summary(item)}</span>
            <.origin_mark
              :if={not scalar?(@spec.of)}
              origin={origin(@names, @path ++ [i], item)}
              path={@path ++ [i]}
            />
            <.field
              :if={scalar?(@spec.of)}
              spec={@spec.of}
              value={item}
              path={@path ++ [i]}
              names={@names}
            />
            <span class="design-item-tools">
              <button
                type="button"
                class="danger"
                phx-click="remove"
                phx-value-path={json(@path ++ [i])}
                title="Remove"
                aria-label="Remove"
              >✕</button>
            </span>
          </header>
          <.field
            :if={not scalar?(@spec.of)}
            spec={@spec.of}
            value={item}
            path={@path ++ [i]}
            names={@names}
          />
        </div>
      </div>
      <button
        type="button"
        class="design-add"
        phx-click="add"
        phx-value-path={json(@path)}
        id={dom_id(@path, "add")}
      >
        Add {String.downcase(@label || "item")}
      </button>
    </section>
    """
  end

  def field(%{spec: %{type: :map}} = assigns) do
    fixed = Schema.fixed_keys(assigns.spec)

    entries =
      case assigns.value do
        %Jason.OrderedObject{values: values} -> Enum.reject(values, &(elem(&1, 0) in fixed))
        _ -> []
      end

    taken = Enum.map(entries, &elem(&1, 0))

    assigns =
      assign(assigns,
        entries: entries,
        choices: key_choices(assigns.spec.key, assigns.names, taken)
      )

    ~H"""
    <section class="design-map" id={dom_id(@path, "map")}>
      <h3 :if={@label} class="design-list-label">{@label}</h3>
      <p :if={@spec[:doc]} class="hint">{@spec.doc}</p>
      <div :if={@spec[:fields]} class="design-object design-map-docs" id={dom_id(@path, "docs")}>
        <.field
          :for={{key, spec} <- @spec.fields}
          spec={spec}
          value={Schema.get(@value, [key])}
          path={@path ++ [key]}
          names={@names}
          label={spec[:label] || key}
        />
      </div>
      <div :for={{key, value} <- @entries} class="design-item" id={dom_id(@path ++ [key], "entry")}>
        <header class="design-item-head">
          <strong><code>{key}</code></strong>
          <span :if={summary(value)} class="design-item-summary">{summary(value)}</span>
          <.origin_mark
            :if={not scalar?(Schema.map_spec(@spec, key))}
            origin={origin(@names, @path ++ [key], value)}
            path={@path ++ [key]}
          />
          <span class="design-item-tools">
            <button
              type="button"
              class="danger"
              phx-click="remove"
              phx-value-path={json(@path ++ [key])}
              title="Remove"
              aria-label={"Remove #{key}"}
            >✕</button>
          </span>
        </header>
        <.field
          spec={Schema.map_spec(@spec, key)}
          value={value}
          path={@path ++ [key]}
          names={@names}
        />
      </div>
      <form phx-submit="add" class="design-add-key" id={dom_id(@path, "add")}>
        <input type="hidden" name="path" value={json(@path)} />
        <select :if={@choices} name="key" aria-label="Key to add">
          <option :for={choice <- @choices} value={choice}>{choice}</option>
        </select>
        <input :if={!@choices} type="text" name="key" placeholder="name" aria-label="Key to add" />
        <button type="submit" disabled={@choices == []}>Add</button>
      </form>
    </section>
    """
  end

  def field(%{spec: %{type: :value}, value: value} = assigns) when is_list(value) do
    ~H"""
    <div class="design-shadow" id={dom_id(@path, "shadow")}>
      <.leaf path={@path} label={@label} doc={@spec[:doc]} origin={origin(@names, @path, @value)}>
        <.value_kind kind="shadow" />
      </.leaf>
      <.field spec={Schema.shadow()} value={@value} path={@path} names={@names} label="Layers" />
    </div>
    """
  end

  # Previews ----------------------------------------------------------------------
  #
  # `names.view` is the last view that built (`Pyro.Studio.Design.view/2`).
  # A preview gets the object it sits in as its value.

  def field(%{spec: %{type: :preview}, names: %{view: nil}} = assigns), do: ~H""

  def field(%{spec: %{type: :preview, kind: :role}} = assigns) do
    assigns = assign(assigns, role: name_atom(assigns.value), view: assigns.names.view)

    ~H"""
    <div class="design-preview-box" id={dom_id(@path, "preview")}>
      <div :for={theme <- @view.themes} class="design-strip" style={"--steps: #{length(@view.steps)}"}>
        <span class="design-strip-theme">{theme.name}</span>
        <.swatch
          :for={step <- @view.steps}
          color={theme.colors[{@role, step.name}]}
          tint={theme.tints[{@role, step.name}]}
          title={"#{@role} #{step.name} (#{theme.name})"}
        />
      </div>
      <.step_labels steps={Enum.map(@view.steps, & &1.name)} />
    </div>
    """
  end

  def field(%{spec: %{type: :preview, kind: :step}} = assigns) do
    view = assigns.names.view
    step = name_atom(assigns.value)

    assigns = assign(assigns, step: step, view: view)

    ~H"""
    <div class="design-preview-box" id={dom_id(@path, "preview")}>
      <div :for={theme <- @view.themes} class="design-strip" style={"--steps: #{length(@view.roles)}"}>
        <span class="design-strip-theme">{theme.name}</span>
        <.swatch
          :for={role <- @view.roles}
          color={theme.colors[{role.name, @step}]}
          tint={theme.tints[{role.name, @step}]}
          title={"#{role.name} #{@step} (#{theme.name})"}
        />
      </div>
      <.step_labels steps={Enum.map(@view.roles, & &1.name)} />
    </div>
    """
  end

  def field(%{spec: %{type: :preview, kind: :separation}} = assigns) do
    view = assigns.names.view
    steps = assigns.value |> Schema.get(["steps"]) |> List.wrap() |> Enum.map(&String.to_atom/1)
    known = Enum.filter(steps, fn s -> Enum.any?(view.steps, &(&1.name == s)) end)

    assigns = assign(assigns, view: view, steps: known)

    ~H"""
    <div :if={@steps != []} class="design-preview-box" id={dom_id(@path, "preview")}>
      <div :for={theme <- @view.themes} class="design-separation">
        <span class="design-strip-theme">{theme.name}</span>
        <div class="design-strip" style={"--steps: #{length(@steps)}"}>
          <span class="design-strip-theme"></span>
          <span :for={step <- @steps} class="design-swatch-label">
            {step} · L {lightness(@view, step, theme.ladder)}
          </span>
        </div>
        <div :for={role <- @view.roles} class="design-strip" style={"--steps: #{length(@steps)}"}>
          <span class="design-strip-theme">{role.name}</span>
          <.swatch
            :for={step <- @steps}
            color={theme.colors[{role.name, step}]}
            title={"#{role.name} #{step} (#{theme.name})"}
          />
        </div>
      </div>
    </div>
    """
  end

  def field(%{spec: %{type: :preview, kind: :tint}} = assigns) do
    view = assigns.names.view
    over = atom_or(Schema.get(assigns.value, ["over"]), :surface)
    steps = assigns.value |> Schema.get(["steps"]) |> List.wrap() |> Enum.map(&String.to_atom/1)
    known = Enum.filter(steps, fn s -> Enum.any?(view.steps, &(&1.name == s)) end)

    assigns = assign(assigns, view: view, steps: known, over: over)

    ~H"""
    <div :if={@steps != []} class="design-preview-box" id={dom_id(@path, "preview")}>
      <div :for={theme <- @view.themes} class="design-tint-theme">
        <span class="design-strip-theme">{theme.name}</span>
        <div
          :for={role <- @view.roles}
          class="design-tint-example"
          style={"background: #{theme.colors[{role.name, @over}]}; color: #{theme.colors[{role.name, :contrast}]}"}
          title={"#{role.name} tints over #{@over} (#{theme.name})"}
        >
          <span class="design-tint-role">{role.name}</span>
          <span
            :for={step <- @steps}
            class="design-tint-chip"
            style={"background: #{theme.colors[{role.name, step}]}"}
          >
            {step}
          </span>
        </div>
      </div>
    </div>
    """
  end

  def field(%{spec: %{type: :preview, kind: :icon}} = assigns) do
    assigns = assign(assigns, d: Schema.get(assigns.value, ["path"]))

    ~H"""
    <div :if={is_binary(@d)} class="design-preview-box design-icon" id={dom_id(@path, "preview")}>
      <svg
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        stroke-width="1.8"
        stroke-linecap="round"
        stroke-linejoin="round"
        role="img"
        aria-label={"Preview of #{List.last(Enum.drop(@path, -1))}"}
      >
        <path d={@d} />
      </svg>
    </div>
    """
  end

  def field(assigns) do
    ~H"""
    <.leaf path={@path} label={@label} doc={@spec[:doc]} origin={origin(@names, @path, @value)}>
      <.input spec={@spec} value={@value} path={@path} names={@names} label={@label} />
    </.leaf>
    """
  end

  attr :path, :list, required: true
  attr :label, :string, default: nil
  attr :doc, :string, default: nil
  attr :origin, :atom, default: nil
  slot :inner_block, required: true

  defp leaf(assigns) do
    ~H"""
    <form
      phx-change="set"
      class={["design-field", @origin && "origin-#{@origin}"]}
      id={dom_id(@path, "set")}
    >
      <input type="hidden" name="path" value={json(@path)} />
      <span :if={@label} class="design-field-label">{@label}</span>
      <span class="design-field-inputs">
        {render_slot(@inner_block)}
        <.origin_mark origin={@origin} path={@path} />
      </span>
      <small :if={@doc} class="design-field-doc">{@doc}</small>
    </form>
    """
  end

  attr :origin, :atom, default: nil
  attr :path, :list, required: true

  # Where an inherited design's value comes from (`Pyro.Studio.Design.Inherit`).
  defp origin_mark(assigns) do
    ~H"""
    <span
      :if={@origin == :inherited}
      class="design-origin inherited"
      id={dom_id(@path, "inherited")}
      title="From the base design. Change it to override it."
    >
      inherited
    </span>
    <span
      :if={@origin == :overridden}
      class="design-origin overridden"
      id={dom_id(@path, "overridden")}
      title="The base design has another value."
    >
      overrides the base
    </span>
    <button
      :if={@origin == :overridden}
      type="button"
      class="link design-reset"
      id={dom_id(@path, "reset")}
      phx-click="reset"
      phx-value-path={json(@path)}
    >
      Reset
    </button>
    """
  end

  # The origin of a value of a design that extends another; nil for an unset
  # value, and without a base.
  defp origin(_names, _path, nil), do: nil
  defp origin(%{inherit: inherit}, path, _value), do: Inherit.origin(inherit, path)
  defp origin(_names, _path, _value), do: nil

  attr :spec, :map, required: true
  attr :value, :any
  attr :path, :list, required: true
  attr :names, :map, required: true
  attr :label, :string

  defp input(%{spec: %{type: :string}} = assigns) do
    ~H"""
    <input
      type="text"
      name="value"
      value={@value}
      phx-debounce="400"
      aria-label={aria(@path, @label)}
      spellcheck="false"
    />
    """
  end

  defp input(%{spec: %{type: :text}} = assigns) do
    ~H"""
    <textarea name="value" phx-debounce="600" aria-label={aria(@path, @label)} rows="2">{@value}</textarea>
    """
  end

  defp input(%{spec: %{type: :number}} = assigns) do
    ~H"""
    <input
      type="number"
      name="value"
      value={@value}
      min={@spec[:min]}
      max={@spec[:max]}
      step={@spec[:step] || "any"}
      phx-debounce="300"
      aria-label={aria(@path, @label)}
    />
    """
  end

  defp input(%{spec: %{type: :boolean}} = assigns) do
    ~H"""
    <input type="hidden" name="value" value="false" />
    <input
      type="checkbox"
      name="value"
      value="true"
      checked={@value == true}
      aria-label={aria(@path, @label)}
    />
    """
  end

  defp input(%{spec: %{type: :enum}} = assigns) do
    ~H"""
    <select name="value" aria-label={aria(@path, @label)}>
      <option :if={@spec[:optional]} value="" selected={is_nil(@value)}>(default)</option>
      <option :for={v <- @spec.values} value={v} selected={v == @value}>{v}</option>
    </select>
    """
  end

  defp input(%{spec: %{type: :ref}} = assigns) do
    assigns = assign(assigns, choices: ref_names(assigns.spec.of, assigns.names))

    ~H"""
    <select name="value" aria-label={aria(@path, @label)}>
      <option :if={@spec[:optional]} value="" selected={is_nil(@value)}>(none)</option>
      <option :if={@value && @value not in @choices} value={@value} selected>
        {@value} (unknown)
      </option>
      <option :for={name <- @choices} value={name} selected={name == @value}>{name}</option>
    </select>
    """
  end

  defp input(%{spec: %{type: :refs}} = assigns) do
    assigns =
      assign(assigns,
        choices: ref_names(assigns.spec.of, assigns.names),
        selected: List.wrap(assigns.value)
      )

    ~H"""
    <input type="hidden" name="values[]" value="" />
    <label :for={name <- @choices} class="design-check">
      <input type="checkbox" name="values[]" value={name} checked={name in @selected} />
      {name}
    </label>
    """
  end

  defp input(%{spec: %{type: :seed}} = assigns) do
    {l, c, h} = seed(assigns.value)
    assigns = assign(assigns, l: l, c: c, h: h)

    ~H"""
    <span class="design-seed-swatch" style={"background: oklch(#{@l * 100}% #{@c} #{@h})"}></span>
    <.slider name="l" label="L" value={@l} min="0" max="1" step="0.005" />
    <.slider name="c" label="C" value={@c} min="0" max="0.37" step="0.001" />
    <.slider name="h" label="H" value={@h} min="0" max="360" step="0.5" />
    """
  end

  defp input(%{spec: %{type: :value}} = assigns) do
    assigns = assign(assigns, parts: Design.value_parts(assigns.value))

    ~H"""
    <.value_kind kind={@parts.kind} />
    <%= case @parts.kind do %>
      <% "number" -> %>
        <input
          type="number"
          name="number"
          value={@parts.number}
          step="any"
          phx-debounce="300"
          aria-label="Number"
        />
      <% kind when kind in ["length", "time"] -> %>
        <input
          type="number"
          name="number"
          value={@parts.number}
          step="any"
          phx-debounce="300"
          aria-label="Number"
        />
        <.unit
          units={if kind == "length", do: Design.length_units(), else: Design.time_units()}
          unit={@parts.unit}
        />
      <% "infinite" -> %>
      <% "easing" -> %>
        <select name="easing" aria-label="Easing">
          <option :for={e <- Design.easings()} value={e} selected={e == @parts.easing}>{e}</option>
        </select>
      <% "fluid" -> %>
        <input
          type="number"
          name="min"
          value={@parts.min}
          step="any"
          phx-debounce="300"
          aria-label="Minimum"
        /> to
        <input
          type="number"
          name="max"
          value={@parts.max}
          step="any"
          phx-debounce="300"
          aria-label="Maximum"
        />
        <.unit units={Design.length_units()} unit={@parts.unit} />
      <% "cubic_bezier" -> %>
        <input
          :for={k <- ~w(x1 y1 x2 y2)a}
          type="number"
          name={k}
          value={Map.get(@parts, k)}
          step="0.01"
          phx-debounce="300"
          aria-label={k}
        />
    <% end %>
    """
  end

  defp input(%{spec: %{type: :color_ref}} = assigns) do
    assigns =
      assign(assigns,
        parts: Design.color_ref_parts(assigns.value),
        steps: assigns.names.steps
      )

    ~H"""
    <select name="kind" aria-label="Kind">
      <option :if={@spec[:optional]} value="unset" selected={@parts.kind == "unset"}>
        (not set)
      </option>
      <option :if={@spec[:none]} value="none" selected={@parts.kind == "none"}>none</option>
      <option value="step" selected={@parts.kind == "step"}>step</option>
      <option value="alpha" selected={@parts.kind == "alpha"}>step with alpha</option>
      <option value="mix" selected={@parts.kind == "mix"}>mix of two steps</option>
    </select>
    <select :if={@parts.kind in ~w(step alpha mix)} name="step" aria-label="Step">
      <option :for={s <- @steps} value={s} selected={s == @parts[:step]}>{s}</option>
    </select>
    <input
      :if={@parts.kind == "alpha"}
      type="number"
      name="alpha"
      value={@parts[:alpha]}
      min="0"
      max="100"
      phx-debounce="300"
      aria-label="Alpha (%)"
    />
    <select :if={@parts.kind == "mix"} name="step_b" aria-label="Second step">
      <option :for={s <- @steps} value={s} selected={s == @parts[:step_b]}>{s}</option>
    </select>
    <input
      :if={@parts.kind == "mix"}
      type="number"
      name="percent"
      value={@parts[:percent]}
      min="0"
      max="100"
      phx-debounce="300"
      aria-label="Percent of the second step"
    />
    """
  end

  attr :kind, :string, required: true

  defp value_kind(assigns) do
    ~H"""
    <select name="kind" aria-label="Kind of value">
      <option
        :for={k <- ~w(number length time infinite easing fluid cubic_bezier shadow)}
        value={k}
        selected={k == @kind}
      >
        {k}
      </option>
    </select>
    """
  end

  attr :units, :list, required: true
  attr :unit, :string, default: nil

  defp unit(assigns) do
    ~H"""
    <select name="unit" aria-label="Unit">
      <option :for={u <- @units} value={u} selected={u == @unit}>{u}</option>
    </select>
    """
  end

  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :min, :string, required: true
  attr :max, :string, required: true
  attr :step, :string, required: true

  defp slider(assigns) do
    ~H"""
    <label class="design-slider">
      <span>{@label}</span>
      <input
        type="range"
        name={@name}
        value={@value}
        min={@min}
        max={@max}
        step={@step}
        phx-throttle="120"
      />
      <output>{@value}</output>
    </label>
    """
  end

  attr :color, :string, required: true
  attr :title, :string, required: true

  attr :tint, :map,
    default: nil,
    doc: "How a tint is made (`%{alpha:, of:, over:}`): the gauge shows it."

  # A tint swatch has a gauge along its bottom: the track is the `over` gray,
  # the fill is the `of` color at the width of its opacity in the tint.
  defp swatch(assigns) do
    assigns =
      assign(assigns,
        pct: assigns.tint && round(assigns.tint.alpha * 100),
        detail:
          assigns.tint &&
            " (tint: #{round(assigns.tint.alpha * 100)}% #{assigns.tint.of_name} over #{assigns.tint.over_name})"
      )

    ~H"""
    <span
      class={["design-swatch", @tint && "tint"]}
      style={"background: #{@color}"}
      title={"#{@title}: #{@color}#{@detail}"}
    >
      <span
        :if={@tint}
        class="design-tint-gauge"
        style={"background: #{@tint.over}"}
        aria-hidden="true"
      >
        <span style={"inline-size: #{@pct}%; background: #{@tint.of}"}></span>
      </span>
    </span>
    """
  end

  attr :steps, :list, required: true

  defp step_labels(assigns) do
    ~H"""
    <div
      class="design-strip design-strip-labels"
      style={"--steps: #{length(@steps)}"}
      aria-hidden="true"
    >
      <span class="design-strip-theme"></span>
      <span :for={step <- @steps} class="design-swatch-label">{step}</span>
    </div>
    """
  end

  defp name_atom(value) do
    case Schema.get(value, ["name"]) do
      name when is_binary(name) and name != "" -> String.to_atom(name)
      _ -> nil
    end
  end

  defp atom_or(name, _default) when is_binary(name) and name != "", do: String.to_atom(name)
  defp atom_or(_name, default), do: default

  defp lightness(view, step, column) do
    Enum.find_value(view.steps, &(&1.name == step && Map.get(&1, column)))
  end

  # A role item in the colors of its role: the light and the dark theme of
  # the design, picked by the Studio color mode with `light-dark()`.
  @role_tokens [
    surface: :surface,
    fill: :subtle,
    hover: :hover,
    border: :selected,
    text: :contrast,
    muted: :contrast_muted,
    accent: :accent
  ]

  defp item_style(:role, item, %{view: %{themes: [_ | _] = themes}}) do
    role = name_atom(item)
    light = Enum.find(themes, &(&1.ladder == :light)) || hd(themes)
    dark = Enum.find(themes, &(&1.ladder == :dark)) || light

    if role && light.colors[{role, :surface}] do
      Enum.map_join(@role_tokens, " ", fn {var, step} ->
        "--role-#{var}: light-dark(#{light.colors[{role, step}]}, #{dark.colors[{role, step}]});"
      end)
    end
  end

  defp item_style(_style, _item, _names), do: nil

  # Helpers ---------------------------------------------------------------------

  defp scalar?(%{type: type}), do: type in [:string, :number, :boolean, :enum, :ref]

  defp item_title(item, i) do
    case Schema.get(item, ["name"]) do
      name when is_binary(name) and name != "" -> name
      _ -> "#{i + 1}"
    end
  end

  # The description of an item or an entry, shown next to its name.
  defp summary(%Jason.OrderedObject{} = value) do
    case value["description"] do
      text when is_binary(text) and text != "" -> text
      _ -> nil
    end
  end

  defp summary(_value), do: nil

  defp key_choices(%{type: :enum, values: values}, _names, taken), do: values -- taken
  defp key_choices(%{type: :ref, of: of}, names, taken), do: ref_names(of, names) -- taken
  defp key_choices(_key, _names, _taken), do: nil

  defp ref_names(:steps, names), do: names.steps
  defp ref_names(:roles, names), do: names.roles
  defp ref_names(:themes, names), do: names.themes
  defp ref_names({:scale, kind}, names), do: Map.get(names.scales, kind, [])

  defp seed(%Jason.OrderedObject{} = o),
    do: {num(o["l"], 0.6), num(o["c"], 0.1), num(o["h"], 250)}

  defp seed(_), do: {0.6, 0.1, 250}

  defp num(n, _default) when is_number(n), do: n
  defp num(_, default), do: default

  defp aria(path, nil), do: path |> Enum.map_join(" ", &to_string/1)
  defp aria(_path, label), do: label

  @doc "The JSON of a path, for the `path` param."
  def json(path), do: Jason.encode!(path)

  @doc "A DOM id for a path."
  def dom_id(path, kind),
    do:
      "design-#{kind}-" <>
        (path |> Enum.map_join("-", &to_string/1) |> String.replace(~r/[^A-Za-z0-9_-]/, "_"))
end
