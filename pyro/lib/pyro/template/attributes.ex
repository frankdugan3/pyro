defmodule Pyro.Template.Attributes do
  @moduledoc """
  The kinds of HTML and WAI-ARIA 1.2 attributes, which decide how a value
  is written in each target.

    * `:boolean` - present or absent (`disabled`, `hidden`).
    * `:aria_bool` - the strings `"true"` and `"false"`, or absent
      (`aria-pressed`, `aria-expanded`).
    * `:aria_true` - `"true"`, or absent (`aria-busy`, `aria-disabled`).
    * `:id_ref` - an id, or a list of ids (`aria-controls`, `for`).
    * `:number` - an integer (`tabindex`, `colspan`).
    * `:property` - a boolean DOM property with no attribute, on an
      `<input>` (`indeterminate`): Solid sets the property
      (`prop:indeterminate`); LiveView renders `data-indeterminate` and the
      component's hook sets the property from it.
    * `:string` - any other attribute, a string.
  """

  @property ~w(indeterminate)

  @boolean ~w(allowfullscreen async autofocus autoplay checked controls default defer disabled
              formnovalidate hidden inert ismap itemscope loop multiple muted nomodule novalidate
              open playsinline readonly required reversed selected data-pyro-sr-only)

  @aria_bool ~w(aria-atomic aria-expanded aria-modal aria-multiline aria-multiselectable
                aria-pressed aria-readonly aria-required aria-selected)

  @aria_true ~w(aria-busy aria-disabled aria-hidden)

  @id_ref ~w(aria-activedescendant aria-controls aria-describedby aria-details aria-errormessage
             aria-flowto aria-labelledby aria-owns for form list popovertarget)

  @number ~w(tabindex colspan rowspan maxlength minlength size cols rows span start
             aria-colcount aria-colindex aria-colspan aria-level aria-posinset aria-rowcount
             aria-rowindex aria-rowspan aria-setsize)

  @doc "The kind of the attribute `name`."
  def kind(name) when is_binary(name) do
    cond do
      name in @boolean -> :boolean
      name in @aria_bool -> :aria_bool
      name in @aria_true -> :aria_true
      name in @id_ref -> :id_ref
      name in @number -> :number
      name in @property -> :property
      true -> :string
    end
  end

  @doc "True for a valid attribute name."
  def valid_name?(name), do: Regex.match?(~r/^[a-z][a-z0-9]*(-[a-z0-9]+)*$|^viewBox$/, name)
end
