defmodule PyroManiac.Navigation.Item do
  @moduledoc """
  A navigation item in `PyroManiac`.

  Represents a single link in the navigation sidebar. Each item must have
  exactly one of `page`, `module`, or `href`:

  - `page` — A page (`PyroManiac.Navigation.Page`: a module with
    `route/0`; validated, authorization-aware). The item opens the route of
    the page, so it has no `path`.
  - `module` — Another module (always visible). It has a `path`.
  - `href` — An external URL (opens in new tab). It has no `path`.

  An item may show a count badge (`PyroManiac.Navigation.Count`).

  Groups are not part of a route. No two routes of the navigation match the
  same URL: `"/recipes/:id"` and `"/recipes/new"` overlap.
  """

  use PyroManiac.Dsl.Entity,
    name: :item,
    args: [:name],
    describe: "Declare a navigation link.",
    entities: [count: [PyroManiac.Navigation.Count]],
    singleton_entity_keys: [:count],
    schema: [
      name: [
        doc: "Unique identifier for this nav item.",
        required: true,
        type: :atom
      ],
      path: [
        doc:
          "URL path of a `module` item (starts with `/`). A `page` item opens the `route` of its page.",
        type: :string
      ],
      label: [
        doc: "Display text. Auto-derived from name if omitted.",
        type: :string
      ],
      decoration: [
        doc:
          "The meaning of the item: `:neutral`, `:info`, `:success`, `:warning`, or `:danger`. Each renderer maps it to its own style.",
        type: {:one_of, PyroManiac.Dsl.Type.decorations()}
      ],
      icon: [
        doc: "Icon name to be passed to the renderer.",
        type: :atom
      ],
      image: [
        doc: "Path or URL to an image (e.g. company logo). Mutually exclusive with `icon`.",
        type: :string
      ],
      image_alt: [
        doc: "Alt text for the image.",
        type: :string
      ],
      page: [
        doc:
          "A page (`PyroManiac.Navigation.Page`: a module with `route/0`). The item opens its route. Validated and authorization-aware.",
        type: :atom
      ],
      module: [
        doc: "Another module. Not validated.",
        type: :atom
      ],
      href: [
        doc: "External URL. Opens in a new tab.",
        type: :string
      ],
      authorizer: [
        doc:
          "Custom authorizer function `(scope -> boolean)`. When set, takes precedence over the authorization of the page (`authorize_with/0`).",
        type: {:fun, [:map], :boolean}
      ]
    ],
    transform: {__MODULE__, :__set_defaults__, []}

  @doc false
  def __set_defaults__(item) do
    {:ok,
     item
     |> Map.update!(:label, fn
       nil -> PyroManiac.Info.field_label(item.name)
       label -> label
     end)}
  end
end
