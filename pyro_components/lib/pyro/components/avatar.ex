defmodule Pyro.Components.Avatar do
  @moduledoc "A user's initials or photo in a circle, in a color that comes from the user."
  use Pyro.Component, design: "design.json"

  component :avatar do
    propagate [:color, :font_size, :font_weight, :line_height]
    description "A user's initials or photo in a circle, in a color that comes from the user."

    guide """
    Set `name`, and `user_id` when two users can have the same name.
    Without `initials`, the avatar shows the first letters of the first and
    the last word of the name. The color comes from a stable hash of
    `user_id` (or of the name) into a hue, so the same user has the same
    color everywhere and in every target; the theme gives its lightness, so
    the initials stay readable in light and dark. Set `src` to show a photo
    instead of the initials.

    The avatar is an image with the name as its accessible name and its
    tooltip. Set `decorative` when the name is already in the text next to
    it. In an avatar stack, the stack is the image, so its avatars need no
    `decorative`.
    """

    prop :name, :string,
      required?: true,
      doc: "The full name of the user: the accessible name and the tooltip."

    prop :initials, :string,
      doc: "The initials, such as \"AL\". Without them, they come from `name`."

    prop :src, :string, doc: "A photo of the user. Without it, the avatar shows the initials."

    prop :user_id, :string,
      doc: "The id of the user. When set, the color comes from it instead of the name."

    prop :size, {:enum, [:sm, :md]}, default: :md, reflect?: true, doc: "The size of the circle."

    prop :decorative, :boolean,
      default: false,
      doc: "When true, assistive technology skips the avatar."

    template ~PYRO"""
    <span
      role={not decorative and "img"}
      aria-label={not decorative and name}
      aria-hidden={decorative and "true"}
      title={name}
      style={"--_avatar-hue: " <> Integer.to_string(hash_hue(user_id || name))}
    >
      <img :if={src != nil} :part="image" src={src} alt="" />
      <span :else :part="initials" aria-hidden="true">{initials || initials(name)}</span>
    </span>
    """

    style ~CSS"""
    :host {
      --_avatar-hue: 0;
      display: inline-flex;
      flex: none;
      align-items: center;
      justify-content: center;
      vertical-align: middle;
      inline-size: --size(avatar);
      block-size: --size(avatar);
      overflow: hidden;
      border: solid --border-width(control) oklch(from --color(primary, selected) l c var(--_avatar-hue));
      border-radius: --radius(pill);
      background-color: oklch(from --color(primary, subtle) l c var(--_avatar-hue));
      color: oklch(from --color(primary, contrast) l c var(--_avatar-hue));
      font-size: --font-size(small);
      font-weight: --font-weight(strong);
      line-height: 1;
      letter-spacing: 0.02em;
      user-select: none;
    }

    :host([data-size="sm"]) {
      inline-size: --size(avatar_sm);
      block-size: --size(avatar_sm);
      font-size: --font-size(caption);
    }

    [part~="image"] {
      inline-size: 100%;
      block-size: 100%;
      object-fit: cover;
    }
    """

    stories do
      story :default do
        props name: "Ada Lovelace", user_id: "u1"

        root tag: :span,
             attrs: [
               role: "img",
               aria_label: "Ada Lovelace",
               title: "Ada Lovelace",
               style: "--_avatar-hue: 76",
               data_size: "md"
             ]

        text :initials, "AL"
        no_part :image
      end

      story :small do
        props name: "Ben Ito", size: :sm
        root attrs: [data_size: "sm"]
        text :initials, "BI"
      end

      story :from_name do
        props name: "Grace Brewster Hopper"
        text :initials, "GH"
      end

      story :initials do
        props name: "Dana Ruiz", initials: "DR2"
        text :initials, "DR2"
      end
    end

    conformance do
      expect "a decorative avatar is hidden from assistive technology" do
        given name: "Ada Lovelace", decorative: true
        root attrs: [aria_hidden: "true"]
        no_attr :role
        no_attr :aria_label
      end

      expect "a photo replaces the initials" do
        given name: "Ada Lovelace",
              src:
                "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 1 1'/%3E"

        part :image
        no_part :initials
      end
    end
  end
end
