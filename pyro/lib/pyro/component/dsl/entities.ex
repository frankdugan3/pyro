defmodule Pyro.Component.Dsl.Prop do
  @moduledoc false
  defstruct [
    :name,
    :type,
    :default,
    :doc,
    :guide,
    :live_view,
    :__spark_metadata__,
    required?: false,
    reflect?: false,
    text?: false
  ]
end

defmodule Pyro.Component.Dsl.Event do
  @moduledoc false
  defstruct [
    :name,
    :doc,
    :on,
    :__spark_metadata__,
    native: false,
    detail: [],
    from_parent?: false
  ]
end

defmodule Pyro.Component.Dsl.Behavior do
  @moduledoc false
  defstruct [:name, :story, :viewport, :__spark_metadata__, steps: []]
end

defmodule Pyro.Component.Dsl.Step do
  @moduledoc false
  defstruct [:kind, :target, :key, :event, :ms, :__spark_metadata__, detail: [], props: []]
end

defmodule Pyro.Component.Dsl.Member do
  @moduledoc false
  defstruct [:module, :as, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Provide do
  @moduledoc false
  defstruct [:name, :value, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.FromParent do
  @moduledoc false
  defstruct [:name, :type, :doc, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Slot do
  @moduledoc false
  defstruct [:name, :doc, :arg, :entry, :__spark_metadata__, required?: false, texts: []]
end

defmodule Pyro.Component.Dsl.Collection do
  @moduledoc false
  defstruct [
    :name,
    :doc,
    :item_slot,
    :item_doc,
    :__spark_metadata__,
    key: :id,
    shape: [],
    whole: false,
    open: true
  ]
end

defmodule Pyro.Component.Dsl.ListValue do
  @moduledoc false
  defstruct [
    :name,
    :prop,
    :slot,
    :event,
    :size,
    :total,
    :doc,
    :__spark_metadata__,
    fields: [],
    events: []
  ]
end

defmodule Pyro.Component.Dsl.Navigation do
  @moduledoc false
  defstruct [:prop, :event, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Lanes do
  @moduledoc false
  defstruct [
    :name,
    :event,
    :rows,
    :add_row,
    :row_search,
    :row_options,
    :add_lane,
    :rename_lane,
    :cancel_rename,
    :move_lane,
    :lane_menu,
    :load_more,
    :__spark_metadata__
  ]
end

defmodule Pyro.Component.Dsl.Range do
  @moduledoc false
  defstruct [
    :name,
    :event,
    :period,
    :date,
    :presence,
    :__spark_metadata__
  ]
end

defmodule Pyro.Component.Dsl.Editable do
  @moduledoc false
  defstruct [
    :name,
    :edit,
    :save,
    :cancel,
    :busy,
    :errors,
    :notice,
    :reload,
    :presence,
    :__spark_metadata__
  ]
end

defmodule Pyro.Component.Dsl.EditPresence do
  @moduledoc false
  defstruct [:prop, :editors, :start, :stop, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Measure do
  @moduledoc false
  defstruct [:name, :by, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Fragment do
  @moduledoc false
  defstruct [:name, :template, :__spark_metadata__, args: []]
end

defmodule Pyro.Component.Dsl.Helper do
  @moduledoc false
  defstruct [
    :name,
    :returns,
    :doc,
    :body,
    :__spark_metadata__,
    private?: false,
    arguments: [],
    examples: []
  ]
end

defmodule Pyro.Component.Dsl.HelperArg do
  @moduledoc false
  defstruct [:name, :type, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.CustomProperty do
  @moduledoc false
  defstruct [:name, :type, :description, :guide, :__spark_metadata__, themeable?: false]
end

defmodule Pyro.Component.Dsl.State do
  @moduledoc false
  defstruct [:name, :type, :default, :doc, :__spark_metadata__, server?: false, reset_on: []]
end

defmodule Pyro.Component.Dsl.Action do
  @moduledoc false
  defstruct [:name, :doc, :__spark_metadata__, steps: [], arguments: []]
end

defmodule Pyro.Component.Dsl.ActionStep do
  @moduledoc false
  defstruct [
    :kind,
    :state,
    :value,
    :event,
    :part,
    :key,
    :when,
    :__spark_metadata__,
    detail: [],
    first: false
  ]
end

defmodule Pyro.Component.Dsl.FocusOnMount do
  @moduledoc false
  defstruct [:part, :when, :__spark_metadata__, first: false]
end

defmodule Pyro.Component.Dsl.Controller do
  @moduledoc false
  defstruct [:path, :__spark_metadata__, props: [], emits: [], format: false]
end

defmodule Pyro.Component.Dsl.Message do
  @moduledoc false
  defstruct [:key, :text, :doc, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.Story do
  @moduledoc false
  defstruct [
    :name,
    :description,
    :locale,
    :time_zone,
    :dir,
    :frame,
    :__spark_metadata__,
    props: [],
    slots: [],
    checks: [],
    handles: []
  ]
end

defmodule Pyro.Component.Dsl.Matrix do
  @moduledoc false
  defstruct [:__spark_metadata__, story: :default, variant: [], theme: [], props: []]
end

defmodule Pyro.Component.Dsl.Expect do
  @moduledoc false
  defstruct [:name, :__spark_metadata__, given: [], slots: [], checks: [], handles: []]
end

defmodule Pyro.Component.Dsl.Check do
  @moduledoc false
  defstruct [:kind, :name, :value, :tag, :module, :__spark_metadata__, attrs: []]
end

defmodule Pyro.Component.Dsl.Reorder do
  @moduledoc false
  defstruct [
    :name,
    :items,
    :handle,
    :emit,
    :groups,
    :rows,
    :status,
    :presence,
    :__spark_metadata__,
    axis: :y,
    drag: :handle,
    nest: false
  ]
end

defmodule Pyro.Component.Dsl.Presence do
  @moduledoc false
  defstruct [
    :prop,
    :move,
    :moving,
    :drops,
    :pick_up,
    :put_down,
    :drop_target,
    :label,
    :__spark_metadata__
  ]
end

defmodule Pyro.Component.Dsl.Motion do
  @moduledoc false
  defstruct [:name, :items, :slide, :flash, :__spark_metadata__, within: :root, lift: :none]
end

defmodule Pyro.Component.Dsl.Slide do
  @moduledoc false
  defstruct [:__spark_metadata__, duration: :base, easing: :standard]
end

defmodule Pyro.Component.Dsl.Flash do
  @moduledoc false
  defstruct [:moved, :__spark_metadata__, duration: :slow, color: :info]
end

defmodule Pyro.Component.Dsl.Roving do
  @moduledoc false
  defstruct [
    :name,
    :activate,
    :past_edge,
    :expand,
    :page,
    :__spark_metadata__,
    on: :root,
    items: :focusable,
    layout: :list,
    orientation: :auto,
    wrap: true,
    tab_stop: false,
    typeahead: false,
    click_on_focus: false
  ]
end

defmodule Pyro.Component.Dsl.ActiveDescendant do
  @moduledoc false
  defstruct [
    :name,
    :control,
    :options,
    :page,
    :filter,
    :choose,
    :empty,
    :__spark_metadata__,
    wrap: false,
    reset: :first,
    typeahead: false,
    selection_follows: false
  ]
end

defmodule Pyro.Component.Dsl.Popover do
  @moduledoc false
  defstruct [:open, :dismiss, :trigger, :__spark_metadata__, on: :root]
end

defmodule Pyro.Component.Dsl.Field do
  @moduledoc false
  defstruct [
    :on,
    :frame,
    :describe,
    :view,
    :display,
    :masked,
    :__spark_metadata__,
    inline: false,
    group: false,
    also: []
  ]
end

defmodule Pyro.Component.Dsl.KeepFocus do
  @moduledoc false
  defstruct [:name, :focus, :fallback, :__spark_metadata__, previous: true]
end

defmodule Pyro.Component.Dsl.Describe do
  @moduledoc false
  defstruct [:on, :by, :key, :base, :__spark_metadata__, invalid: false]
end

defmodule Pyro.Component.Dsl.ZoomKeys do
  @moduledoc false
  defstruct [:name, :items, :event, :__spark_metadata__]
end

defmodule Pyro.Component.Dsl.ScrollRange do
  @moduledoc false
  defstruct [:name, :on, :__spark_metadata__, margin: 7, debounce: 300]
end

defmodule Pyro.Component.Dsl.Zoned do
  @moduledoc false
  defstruct [:name, :value, :control, :time_zone, :kind, :__spark_metadata__, emit: []]
end

defmodule Pyro.Component.Dsl.Announce do
  @moduledoc false
  defstruct [:name, :__spark_metadata__, politeness: :polite]
end

defmodule Pyro.Component.Dsl.Disclosure do
  @moduledoc false
  defstruct [:on, :toggle, :__spark_metadata__, open: :open]
end
