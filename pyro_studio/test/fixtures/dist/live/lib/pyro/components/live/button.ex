defmodule Pyro.Components.Live.Button do
  @moduledoc false
  use Phoenix.Component

  attr :intent, :string, default: "neutral"
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block
  slot :icon

  def button(assigns) do
    ~H"""
    <button class={["pyro-button", @class]} data-intent={@intent} {@rest}>{render_slot(@icon)}{render_slot(@inner_block)}</button>
    """
  end
end
