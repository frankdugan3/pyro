defmodule Pyro.Exemplars.Bytes do
  @moduledoc false
  # `format(size, :bytes)`: "512 B", "1.2 KB" (one decimal under 10), with
  # the locale's decimal separator: `<Lib>.Live.Format.bytes/1` in
  # LiveView, `format.bytes` in Solid. The stories hold the rounding edges,
  # so both targets give the same text.
  use Pyro.Component, design: "../design.json"

  component :ex_bytes do
    description "A size in bytes."
    guide "An exemplar of `format(size, :bytes)`."

    prop :size, :integer, required?: true, doc: "The size, in bytes."

    template ~PYRO"""
    <p><span :part="size">{format(size, :bytes)}</span></p>
    """

    stories do
      story :bytes do
        props size: 1023
        text :size, "1023 B"
      end

      story :kilobytes do
        props size: 1250
        text :size, "1.2 KB"
      end

      story :ten do
        props size: 10_239
        text :size, "10 KB"
      end

      story :rounds_up do
        props size: 1_048_575
        text :size, "1.0 MB"
      end

      story :megabytes do
        props size: 52_428_800
        text :size, "50 MB"
      end

      story :german do
        locale "de"
        props size: 3_565_158
        text :size, "3,4 MB"
      end
    end
  end
end
