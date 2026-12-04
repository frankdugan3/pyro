defmodule Pyro.Components.AvatarStack do
  @moduledoc "The users of a record, as one image: overlapping avatars and a count of the rest."
  use Pyro.Component, design: "design.json"

  component :avatar_stack do
    description "The users of a record, as one image: overlapping avatars and a count of the rest."

    guide """
    Give the users in `users` (each an avatar, colored by its `id`), or
    put avatars in the default slot, and set `label` to a sentence that
    names the users, such as "Viewing: Ana, Ben". The stack is one image:
    `label` is its accessible name and its tooltip, and the avatars inside
    it are presentational, so they need no `decorative`. To show at most a
    few users, render the first ones and set `more` to the count of the
    rest: the stack ends with "+N". Give the avatars the stack's `size`. Do
    not render an empty stack.
    """

    prop :label, :string,
      text?: true,
      required?: true,
      doc: "The accessible name and the tooltip, such as \"Viewing: Ana, Ben\"."

    prop :more, :integer,
      doc: "How many users are not shown. With it, the stack ends with \"+N\"."

    prop :size, {:enum, [:sm, :md]},
      default: :sm,
      reflect?: true,
      doc: "The size of the \"+N\" mark; give the avatars the same size."

    collection :users do
      doc "The users, each an avatar before those of the slot: `id` and `name`, and `initials` when they are not those of the name."
      shape id: :string, name: :string, initials: {:optional, :string}
      whole true
    end

    slot :inner_block, doc: "The avatars."

    template ~PYRO"""
    <span role="img" aria-label={label} title={label}>
      <Pyro.Components.Avatar
        :for={user <- users}
        :key={user.id}
        name={user.name}
        initials={user.initials}
        user_id={user.id}
        size={size}
      />
      <:slot />
      <span :if={more != nil and more > 0} :part="more" aria-hidden="true">+{more}</span>
    </span>
    """

    style ~CSS"""
    :host {
      display: inline-flex;
      align-items: center;
      vertical-align: middle;
    }

    /* Each avatar after the first overlaps the one before it, and the one
       under the pointer lifts above its neighbors. */
    :host > * {
      position: relative;
      border-radius: --radius(pill);
      box-shadow: 0 0 0 --border-width(strong) --color(neutral, surface);
      transition: translate --duration(fast) --easing(standard);
    }

    :host > * + * {
      margin-inline-start: calc(-1 * --space(2));
    }

    :host > *:hover {
      z-index: --z(raised);
      translate: 0 calc(-1 * --space(1));
    }

    [part~="more"] {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      min-inline-size: --size(avatar_sm);
      block-size: --size(avatar_sm);
      padding-inline: --space(1);
      background-color: --color(neutral, hover);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(caption);
      font-weight: --font-weight(strong);
    }

    :host([data-size="md"]) [part~="more"] {
      min-inline-size: --size(avatar);
      block-size: --size(avatar);
    }
    """

    stories do
      story :default do
        props label: "Viewing: Ana Lima, Ben Ito, Cleo Park"

        slots inner_block: [
                {Pyro.Components.Avatar, name: "Ana Lima", size: :sm},
                {Pyro.Components.Avatar, name: "Ben Ito", size: :sm},
                {Pyro.Components.Avatar, name: "Cleo Park", size: :sm}
              ]

        root tag: :span,
             attrs: [role: "img", aria_label: "Viewing: Ana Lima, Ben Ito, Cleo Park"]

        no_part :more
      end

      story :more do
        props label: "Assigned: Ana Lima, Ben Ito and 3 others", more: 3

        slots inner_block: [
                {Pyro.Components.Avatar, name: "Ana Lima", size: :sm},
                {Pyro.Components.Avatar, name: "Ben Ito", size: :sm}
              ]

        text :more, "+3"
      end

      story :users do
        props label: "Viewing: Ana Lima, Ben Ito",
              users: [%{id: "u1", name: "Ana Lima"}, %{id: "u2", name: "Ben Ito", initials: "BI"}]

        no_part :more
      end

      story :medium do
        props label: "Owners: Ana Lima and 12 others", more: 12, size: :md
        slots inner_block: [{Pyro.Components.Avatar, name: "Ana Lima"}]
        root attrs: [data_size: "md"]
      end
    end

    conformance do
      expect "no mark when no user is left out" do
        given label: "Viewing: Ana Lima", more: 0
        slots inner_block: [{Pyro.Components.Avatar, name: "Ana Lima", size: :sm}]
        no_part :more
      end
    end
  end
end
