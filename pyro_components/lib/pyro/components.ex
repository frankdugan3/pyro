defmodule Pyro.Components do
  @moduledoc """
  The Pyro component library. Its look is the design file `design.json`
  (`Pyro.Design`).

  ## Inline styles

  A component writes no inline style, except a private custom property
  that it computes for each instance, such as Avatar's
  `style={"--_avatar-hue: " <> ...}`, which its `~CSS` reads. The caller's
  `style` comes after it.
  """
  use Pyro.Library,
    design: "design.json",
    frameworks: [
      Pyro.Frameworks.LiveView,
      Pyro.Frameworks.Solid
    ],
    components: [
      # Group 0, the working set:
      Pyro.Components.Icon,
      Pyro.Components.Spinner,
      Pyro.Components.Button,
      Pyro.Components.LinkButton,
      # Group 1, static primitives (plans/dsl.md 7):
      Pyro.Components.LiveRegion,
      Pyro.Components.IconButton,
      Pyro.Components.Avatar,
      Pyro.Components.AvatarStack,
      Pyro.Components.PageFrame,
      Pyro.Components.Row,
      # Group 2, static with messages (plans/dsl.md 8.3):
      Pyro.Components.Link,
      Pyro.Components.Badge,
      Pyro.Components.Decorated,
      Pyro.Components.Notice,
      Pyro.Components.Value,
      Pyro.Components.PageHeader,
      Pyro.Components.Skeleton,
      Pyro.Components.FormGrid,
      Pyro.Components.Table,
      # Group 3, client behavior (plans/dsl.md 8.4):
      Pyro.Components.Section,
      Pyro.Components.Pagination,
      Pyro.Components.Toolbar,
      Pyro.Components.Popover,
      Pyro.Components.Preferences,
      Pyro.Components.CopyButton,
      # Group 4, families (plans/dsl.md 8.5):
      Pyro.Components.Tab,
      Pyro.Components.Tabs,
      Pyro.Components.Step,
      Pyro.Components.Steps,
      Pyro.Components.MenuItem,
      Pyro.Components.MenuSeparator,
      Pyro.Components.MenuGroup,
      Pyro.Components.Menu,
      Pyro.Components.NavItem,
      Pyro.Components.NavGroup,
      Pyro.Components.NavMenu,
      # Group 5, overlays (plans/dsl.md 8.6):
      Pyro.Components.Dialog,
      Pyro.Components.Drawer,
      Pyro.Components.AppShell,
      Pyro.Components.ConfirmDialog,
      Pyro.Components.CommandItem,
      Pyro.Components.CommandGroup,
      Pyro.Components.CommandPalette,
      Pyro.Components.KeyboardHelp,
      Pyro.Components.Toast,
      Pyro.Components.Toaster,
      # Group 6, inputs (plans/dsl.md 8.7):
      Pyro.Components.Field,
      Pyro.Components.TextInput,
      Pyro.Components.Textarea,
      Pyro.Components.Checkbox,
      Pyro.Components.Switch,
      Pyro.Components.TriState,
      Pyro.Components.Select,
      Pyro.Components.Fieldset,
      Pyro.Components.CheckboxGroup,
      Pyro.Components.Listbox,
      Pyro.Components.DateInput,
      Pyro.Components.TimeInput,
      Pyro.Components.DatetimeInput,
      Pyro.Components.Combobox,
      Pyro.Components.Attachment,
      Pyro.Components.AttachmentList,
      Pyro.Components.FileInput,
      # Group 7, filters (plans/dsl.md 9.2):
      Pyro.Components.ValueInput,
      Pyro.Components.FilterChip,
      Pyro.Components.FilterBar,
      Pyro.Components.FilterEditor,
      Pyro.Components.FilterBuilder,
      Pyro.Components.SortMenu,
      Pyro.Components.PresetMenu,
      # Group 8, data (plans/dsl.md 9.2):
      Pyro.Components.List,
      Pyro.Components.CardGrid,
      Pyro.Components.EmptyState,
      Pyro.Components.ErrorState,
      Pyro.Components.FormItem,
      Pyro.Components.TreeView,
      Pyro.Components.DataTable,
      Pyro.Components.KanbanBoard,
      # Group 9, time (plans/dsl.md 9.2):
      Pyro.Components.Calendar,
      Pyro.Components.Timeline,
      Pyro.Components.Gantt,
      # Group 10, additions:
      Pyro.Components.RadioGroup,
      Pyro.Components.Tooltip,
      Pyro.Components.Progress,
      Pyro.Components.Time,
      Pyro.Components.DurationInput,
      Pyro.Components.RangeInput,
      Pyro.Components.AttachmentBadge,
      Pyro.Components.Metric,
      Pyro.Components.BarChart,
      Pyro.Components.PivotTable,
      Pyro.Components.LineChart,
      Pyro.Components.AreaChart,
      Pyro.Components.StackedBarChart,
      Pyro.Components.DonutChart,
      Pyro.Components.Sparkline,
      Pyro.Components.DashboardGrid,
      Pyro.Components.DashboardTile,
      # Group 11, collaboration (plans/pyro.md 6.8):
      Pyro.Components.Comments,
      Pyro.Components.Notifications,
      Pyro.Components.AccountMenu,
      # Group 12, records (plans/directives.md 8):
      Pyro.Components.Card
    ]

  description "Accessible, themeable components for pyro_maniac applications."
  locales ["en", "de"]

  guide """
  Every component reads its look from the design file `design.json`
  (`Pyro.Design`), which Pyro Studio's design page edits. Change the look
  there, not in component styles.
  """
end
