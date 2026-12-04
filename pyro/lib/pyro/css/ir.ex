defmodule Pyro.CSS.IR do
  @moduledoc """
  The lowered CSS of a component.

  A component stylesheet has a fixed shape, so the IR is flat: a list of
  rules. Each rule has a selector list, declarations and the at-rule
  conditions that wrap it. `Pyro.CSS.Printer` turns it into light-DOM CSS,
  scoped to the root class of the component.

  `keyframes` holds the `@keyframes` rules of the stylesheet, as CSS text.
  Their names start with the name of the component, so they do not clash
  in light DOM.

  `derived` holds the generated custom properties that the tokens emitter
  declares in `tokens.css`, such as `--pyro-color-primary-surface-75`.
  """
  defstruct rules: [], derived: [], tokens: [], custom_properties: [], keyframes: []
end

defmodule Pyro.CSS.IR.Selector do
  @moduledoc """
  One selector of the fixed structure, as the `~CSS` of a component writes
  it: `:host` is the root, and parts are `[part~="..."]`.

    * `host` - `nil`, or a list of host conditions: `{:attr, name, value | nil}`,
      `{:not_attr, name}`, `{:state, name}` and `{:pseudo, text}` (a
      pseudo-class inside `:host(...)`, such as `":hover"`)
    * `parent` - in a family member, `nil` or `{root_module, conditions}`:
      `:parent([data-orientation="vertical"])` selects by the family root's
      reflected attributes, with `{:attr, name, value | nil}` conditions
    * `ancestors` - the parts before `part`, from the outside in, as
      `{part, pseudos, combinator}`. `combinator` joins the part to the next
      one: `:descendant`, `:child`, `:next_sibling` or
      `:subsequent_sibling`. For example
      `[part~="card"]:hover > [part~="menu"]` has the ancestor
      `{:card, [":hover"], :child}`.
    * `part` - `nil`, or the part name
    * `pseudos` - pseudo-classes and pseudo-elements on the part or host, as CSS text
    * `slotted` - `nil`, or the CSS text inside `::slotted()`
    * `child` - true for `:host > *`: the selector starts at the children of
      the root (slot content and nested components' roots), and `part` and
      the ancestors are `:*`, a child, as in `:host > * + *`
    * `descendant` - `nil`, or, in a part with the concept `rich_text`, the
      CSS text of the elements inside it, by tag, such as `a:hover` or
      `:where(ul, ol) > li`
  """
  defstruct host: nil,
            ancestors: [],
            part: nil,
            pseudos: [],
            slotted: nil,
            child: false,
            parent: nil,
            descendant: nil
end

defmodule Pyro.CSS.IR.Rule do
  @moduledoc """
  A style rule. `conditions` lists the wrapping at-rules from the outside in,
  as `{name, prelude}`, such as `{"media", "(width >= 80rem)"}`.
  """
  defstruct selectors: [], declarations: [], conditions: [], location: nil, expand_only: false
end

defmodule Pyro.CSS.IR.Decl do
  @moduledoc """
  A declaration.

  `value` is the lowered CSS with `css_functions: :expand`. `native` is the
  CSS with `css_functions: :native`: `--color()` and design functions stay
  calls of real `@function` rules, and `--default()`, `--mix()` and the
  scale accessors, which only read custom properties, are lowered.
  `source` is `:style` or `:concept`.
  """
  defstruct [:property, :value, :native, :location, source: :style]
end
