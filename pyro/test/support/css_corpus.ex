defmodule Pyro.CSSCorpus do
  @moduledoc false
  # Stylesheets that the CSS parser must round-trip losslessly and that the
  # CSS formatter must format idempotently without changing their meaning.

  def button do
    """
    :host{--_bg:--color(neutral,surface);--_fg:--color(neutral, contrast);
      --_border: --color(neutral, accent);
      --_hover-bg: --color(neutral, hover);
      --_control-block-size: --default(control-block-size, --size(control));
    }

    [part~="base"] {
      min-block-size: var(--_control-block-size);
      padding-inline: --fluid(0.5rem, 0.75rem);
      color: var(--_fg);
      border: solid --border-width(control) var(--_border);
      border-radius: --radius(control);
      background: var(--_bg);

      &:hover { background: var(--_hover-bg) }
    }

    :host([intent="confirm"]) {
      --_bg: --color(primary, contrast);
      --_fg: --color(primary, surface);
      --_hover-bg: --mix(--color(primary, contrast), --color(primary, surface), 15%);
    }

    :host(:state(disabled)) {
      color: --color(neutral, contrast, 40%);
    }
    """
  end

  def sources do
    [
      button(),
      "",
      "a{}",
      ":host { display: block }\n",
      "/* only a comment */\n",
      ":host>a,b   ~ c{color:red;margin:0 ,1px}\n",
      "/* host */\n:host {\n  color: red; /* why */ display: flex;\n  /* end */\n}\n",
      """
      [part~="list"] {
        display: grid;
        gap: --space(2);
        grid-template-columns: repeat(auto-fill, minmax(12rem, 1fr));

        & > [part~="item"]:not(:last-child) {
          border-block-end: 1px solid --color(neutral, accent);
        }
      }
      """,
      """
      @media (prefers-reduced-motion: reduce) {
        [part~="panel"] {
          transition: none;
        }
      }

      @container (inline-size > 40rem) {
        [part~="grid"] { grid-template-columns: 1fr 2fr }
      }
      """,
      """
      :host {
        --_shadow: 0 1px 2px rgb(0 0 0 / 0.2), 0 4px 8px rgb(0 0 0 / 0.1);
        box-shadow: var(--_shadow) !important;
        font: 600 1rem/1.5 system-ui, sans-serif;
        content: "a \\"quoted\\" string";
        inline-size: calc(100% - 2 * --space(3));
      }
      """,
      """
      @keyframes spin {
        from { transform: rotate(0deg) }
        to { transform: rotate(360deg) }
      }

      [part~="spinner"] {
        animation: spin 1s linear infinite;
      }
      """,
      """
      :host(:state(open)) [part~="popover"],
      :host([open]) [part~="popover"] {
        opacity: 1;
        translate: 0 0;

        @starting-style {
          opacity: 0;
          translate: 0 -0.25rem;
        }
      }
      """
    ]
  end
end
