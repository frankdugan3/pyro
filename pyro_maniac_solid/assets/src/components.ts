// The components of the application that the runtime renders through.
//
// The runtime has no design of its own: the app components get the data
// and give plain props to these components. An application implements each
// one (its core components, which it also uses outside PyroManiac), and
// gives them to <PyroManiacProvider components>; the default is the Pyro
// components (`pyroComponents`).
//
// The props are values (Solid 2: the parent calls its accessors). A
// callback that gives content (`cell`, `renderCard`) returns JSX.

import type { Component } from 'solid-js';
import type { JSX } from '@solidjs/web';
import type { IconName } from '@pyro/solid';

/** The name of an icon of the design (`PyroIcons`; an app adds its own by declaration merging). */
export type { IconName };

export type Decoration = string;

/** The content role of an input or a value: the width of its track. */
export type Size = 'code' | 'term' | 'name' | 'phrase' | 'prose';

/**
 * The width of a page, a view, or a dialog, by the intent of its content
 * (the `width` of the DSL): `full` the whole content area (the default),
 * `record` one record, `form` a form, `prose` reading text. Each
 * application maps them to its own sizes.
 */
export type Width = 'full' | 'record' | 'form' | 'prose';

/** The axis of a layout (tabs, steps, a board, a timeline, the navigation). */
export type Orientation = 'horizontal' | 'vertical';

export interface UserSummary {
  id: string;
  name: string;
  initials: string;
}

// Primitives -----------------------------------------------------------------

export interface ButtonProps {
  /** The text of the button. */
  label: string;
  variant?: 'primary' | 'secondary' | 'ghost' | 'danger';
  size?: 'sm' | 'md';
  /** An icon before the text. For a button with only an icon, use `IconButton`. */
  icon?: IconName;
  type?: 'button' | 'submit' | 'reset';
  disabled?: boolean;
  /** A busy state: disabled, with a spinner, and `aria-busy`. */
  busy?: boolean;
  /** A toggle button (`aria-pressed`). */
  pressed?: boolean;
  /** A disclosure (`aria-expanded`), with the id of what it controls. */
  expanded?: boolean;
  controls?: string;
  /** The keyboard shortcut, shown beside the label (for example "⌘K"). */
  shortcut?: string;
  title?: string;
  /** A link button. */
  href?: string;
  onClick?: (event: MouseEvent) => void;
  ref?: (element: HTMLElement) => void;
}

/** A button that shows only an icon; `label` is its accessible name and its tooltip. */
export interface IconButtonProps {
  icon: IconName;
  label: string;
  /** The look; the default is `ghost`. */
  variant?: 'primary' | 'secondary' | 'ghost' | 'danger';
  size?: 'sm' | 'md';
  type?: 'button' | 'submit' | 'reset';
  disabled?: boolean;
  /** A busy state: disabled, with a spinner instead of the icon, and `aria-busy`. */
  busy?: boolean;
  /** A toggle button (`aria-pressed`). */
  pressed?: boolean;
  /** A disclosure (`aria-expanded`), with the id of what it controls. */
  expanded?: boolean;
  controls?: string;
  /** The tooltip, when it differs from the label. */
  title?: string;
  onClick?: (event: MouseEvent) => void;
  ref?: (element: HTMLElement) => void;
}

export interface LinkProps {
  href: string;
  children: JSX.Element;
  /** An external link: a new tab, marked as external. */
  external?: boolean;
  /** The link of the current page (`aria-current="page"`). */
  current?: boolean;
  onClick?: (event: MouseEvent) => void;
}

export interface IconProps {
  name: IconName;
  /** The text alternative; without it, the icon is decorative. */
  label?: string;
}

export interface BadgeProps {
  decoration?: Decoration | null;
  icon?: IconName;
  children: JSX.Element;
}

/** A value with the style of its decoration, not by color only (an icon or a hidden text for a state). */
export interface DecoratedProps {
  decoration: Decoration | null;
  children: JSX.Element;
}

export interface AvatarProps {
  user: UserSummary;
  size?: 'sm' | 'md';
}

/** The users who view or edit, as a stack of avatars. */
export interface AvatarStackProps {
  users: UserSummary[];
  /** The accessible label of the stack ("Viewing: Ana, Ben"). */
  label: string;
  max?: number;
}

export interface SpinnerProps {
  label?: string;
}

/** A placeholder of the layout of a view while it loads first. */
export interface SkeletonProps {
  variant: 'table' | 'cards' | 'list' | 'calendar' | 'board' | 'form' | 'text';
  rows?: number;
}

export interface VisuallyHiddenProps {
  children: JSX.Element;
}

/** A polite (or assertive) live region that announces its message. */
export interface LiveRegionProps {
  message: string;
  politeness?: 'polite' | 'assertive';
}

/** A short hint, shown on hover and on focus of its trigger (the children, else an info icon). */
export interface TooltipProps {
  text: string;
  /** The accessible name of the trigger when it is an icon. */
  label?: string;
  placement?: 'top' | 'bottom' | 'start' | 'end';
  children?: JSX.Element;
  /** The trigger is also a button. */
  onPress?: () => void;
}

/** A progress bar; without `value`, indeterminate. */
export interface ProgressProps {
  label: string;
  value?: number | null;
  /** The value of a full bar; default 100. */
  max?: number;
  showValue?: boolean;
  hideLabel?: boolean;
  decoration?: Decoration | null;
  size?: 'sm' | 'md';
}

/** A moment as text: relative ("3 hours ago", following the clock), or a date and time. */
export interface TimeProps {
  /** An ISO 8601 date-time. */
  value: string;
  display?: 'relative' | 'datetime' | 'date';
  /** A relative time follows the clock; default true. */
  live?: boolean;
}

/** A file in a line of text (a cell): an icon by type, the name, the size, a link. */
export interface AttachmentBadgeProps {
  name: string;
  /** In bytes. */
  size?: number | null;
  contentType?: string | null;
  url?: string | null;
  download?: boolean;
}

export interface EmptyStateProps {
  title: string;
  description?: string;
  icon?: IconName;
  /** A button: create, or Clear the filter. */
  action?: JSX.Element;
}

export interface ErrorStateProps {
  title: string;
  message?: string;
  onRetry?: () => void;
}

export interface NoticeProps {
  decoration?: Decoration;
  title?: string;
  children?: JSX.Element;
  actions?: JSX.Element;
  onDismiss?: () => void;
}

// Overlays -------------------------------------------------------------------

/**
 * What a `Dialog` and a `Drawer` share: the focus goes in when it opens
 * and stays in, Escape asks to close, and the focus returns to the element
 * that opened it. On a phone (40rem or less) both are a full-screen sheet.
 */
export interface ModalProps {
  open: boolean;
  title: string;
  description?: JSX.Element;
  /**
   * The close request, with its reason: × (`close`), Escape (`escape`), a
   * press outside (`outside`), or the Back of the header of a layer
   * (`back`). The caller decides (the unsaved-changes guard); to keep the
   * dialog open, leave `open` as it is.
   */
  onClose: (reason: DismissReason) => void;
  headerActions?: JSX.Element;
  footer?: JSX.Element;
  /** The heading above the title (a presence stack, a status). */
  meta?: JSX.Element;
  /**
   * The trail of a layer (`link_to ... open :stack`): the cards below it,
   * from the page up ("Batch B-12 › Recipe IPA"). A wide screen shows the
   * crumbs above the title; each one closes the layers above its card. A
   * phone shows "‹ <the last crumb>" in place of × (the component's
   * `back_label`), which closes this layer (`onClose('back')`).
   */
  trail?: DialogCrumb[];
  /**
   * The depth of a layer (`link_to ... open :stack`): 0 for the card of the
   * page, 1 for the first layer over it. A deeper dialog is offset, so the
   * one below shows at its edges.
   */
  level?: number;
  /** A dialog below the top layer: it shows, but takes no focus and no input. */
  inert?: boolean;
  /**
   * The content. When the dialog opens, the focus moves to the element of
   * the content with `autofocus` or `data-initial-focus`, else to its first
   * control; it goes back to the element that had it when the dialog closes.
   */
  children?: JSX.Element;
}

/** A dialog in the middle of the page. */
export interface DialogProps extends ModalProps {
  /** The width by its size; `width` (an intent of the DSL) wins over it. */
  size?: 'sm' | 'md' | 'lg' | 'xl';
  /** The width by the intent of the content (`size` of a `:card`). */
  width?: Width;
  /** `alertdialog` for a confirmation. */
  role?: 'dialog' | 'alertdialog';
  /** The level of the title's heading: 2 by default (the content's sections are 3). It does not change with `level`. */
  headingLevel?: 1 | 2 | 3 | 4 | 5 | 6;
}

/** A panel at the end side of the page; a deeper layer is narrower. */
export type DrawerProps = ModalProps;

/** Why a dialog or a drawer asks to close (`ModalProps.onClose`). */
export type DismissReason = 'close' | 'escape' | 'outside' | 'back';

/** One card below a layer in its trail. */
export interface DialogCrumb {
  label: string;
  /** Closes the layers above this card. */
  onSelect: () => void;
}

/** Why a confirmation was cancelled: its Cancel button, or a dismiss of the dialog. */
export type ConfirmDismissReason = 'cancel' | 'close' | 'escape' | 'outside';

export interface ConfirmDialogProps {
  open: boolean;
  title: string;
  message: string;
  confirmLabel: string;
  /** The text of the Cancel button, when it is not the library's "Cancel". */
  cancelLabel?: string;
  danger?: boolean;
  busy?: boolean;
  error?: string | null;
  onConfirm: () => void;
  /** The confirmation was cancelled, with its reason. */
  onCancel: (reason: ConfirmDismissReason) => void;
}

export interface PopoverProps {
  open: boolean;
  /** The element that the popover is attached to; the focus returns to it. */
  anchor: HTMLElement | undefined;
  label: string;
  onClose: () => void;
  children: JSX.Element;
}

/** An item of a row menu, as data: the data components render it as a `MenuItem`. */
export interface MenuItem {
  id: string;
  label: string;
  icon?: IconName;
  danger?: boolean;
  disabled?: boolean;
  /** A link item. */
  href?: string;
  onSelect?: () => void;
}

/** A menu button (⋯) and its menu (`role="menu"`, the arrow keys): its items are `MenuItem` children. */
export interface MenuProps {
  /** The accessible name of the button ("Actions for B-2026-043"). */
  label: string;
  icon?: IconName;
  /** Show the label in the button; else an icon button. */
  showLabel?: boolean;
  /** The items: `MenuItem` components. */
  children: JSX.Element;
}

/** An item of a `Menu`: an action, a link, or a checkable item. Its children are its label. */
export interface MenuItemProps {
  id: string;
  icon?: IconName;
  danger?: boolean;
  disabled?: boolean;
  /** A link item. */
  href?: string;
  /** A checkable item (`menuitemcheckbox`, or `menuitemradio` in a group): `onSelect` sets `checked`. Default `action`. */
  kind?: 'action' | 'checkbox' | 'radio';
  checked?: boolean;
  onSelect?: () => void;
  children: JSX.Element;
}

/** A named run of the items of a `Menu` (the radio items of one choice). */
export interface MenuGroupProps {
  label: string;
  /** The items: `MenuItem` components. */
  children: JSX.Element;
}

/** A line between two runs of the items of a `Menu` (before Delete). */
export type MenuSeparatorProps = Record<string, never>;

export interface ToastOptions {
  /**
   * The id of the toast. A toast with the id of one that shows replaces it
   * (a progress, "Saved" after "Saving"). Default: a new id.
   */
  id?: string;
  decoration?: Decoration;
  title?: string;
  message: string;
  action?: { label: string; onClick: () => void };
  /**
   * The time it shows, in milliseconds. Default: the time of the component
   * (by the length of the text; longer with an action or for danger).
   */
  duration?: number;
}

// Layout ---------------------------------------------------------------------

export interface PageHeaderProps {
  title: string;
  /** The heading level: 1 on a page. */
  level?: 1 | 2;
  description?: JSX.Element;
  /** A link back (a card on a full page: back to the list). */
  back?: { href: string; label: string };
  /** Beside the title: the presence, a status. */
  meta?: JSX.Element;
  actions?: JSX.Element;
}

/**
 * The frame of a page: the header, the tabs of its views, and the open view.
 * It fills the content area (`full`), or is narrower for its intent.
 */
export interface PageFrameProps {
  width?: Width;
  children?: JSX.Element;
}

/** A tab list (`role="tablist"`, the arrow keys) and the panel of the selected tab. */
export interface TabsProps {
  label: string;
  selected: string;
  onSelect: (id: string) => void;
  /** `vertical`: the tab list at the side of the panel (Up and Down). Default `horizontal`. */
  orientation?: Orientation;
  /** The tabs: `Tab` components. */
  children: JSX.Element;
  /** The content of the selected tab. Without it, there is no panel. */
  panel?: JSX.Element;
}

/** A tab of `Tabs`. Its children are its label. */
export interface TabProps {
  id: string;
  count?: number | null;
  /** The number of errors on the tab, named in text. */
  errors?: number;
  href?: string;
  children: JSX.Element;
}

export interface SectionProps {
  title?: string;
  description?: JSX.Element;
  level?: 2 | 3 | 4;
  /** A disclosure: the heading is a button with `aria-expanded`. */
  collapsible?: boolean;
  open?: boolean;
  onToggle?: (open: boolean) => void;
  actions?: JSX.Element;
  children: JSX.Element;
}

/** A grid of form items and values, whose tracks come from the size of each item. */
export interface FormGridProps {
  maxColumns?: number | null;
  children: JSX.Element;
}

export interface FormItemProps {
  size: Size;
  children: JSX.Element;
}

/** Children on one line when there is room; they wrap as a unit. */
export interface RowProps {
  children: JSX.Element;
}

export interface ToolbarProps {
  label: string;
  children: JSX.Element;
}

/** A value in view mode, with its label. */
export interface ValueProps {
  label: string;
  description?: JSX.Element;
  size?: Size;
  /** The label is for assistive technology only (a part of a compound). */
  hideLabel?: boolean;
  /** A sensitive value: dots instead of the content. With `onReveal`, a Show button calls it; then clear `masked`. */
  masked?: boolean;
  onReveal?: () => void;
  children: JSX.Element;
}

// Inputs ---------------------------------------------------------------------

/** What every input has. The input renders its label, its help text, and its error. */
export interface InputBase {
  id: string;
  name: string;
  label: string;
  description?: JSX.Element;
  error?: string | null;
  required?: boolean;
  disabled?: boolean;
  readOnly?: boolean;
  autofocus?: boolean;
  /** The label is for assistive technology only (a part of a compound, a cell). */
  hideLabel?: boolean;
  size?: Size;
}

export interface TextInputProps extends InputBase {
  type?: 'text' | 'email' | 'tel' | 'url' | 'search' | 'password' | 'number';
  value: string;
  placeholder?: string;
  min?: number;
  max?: number;
  step?: number | 'any';
  maxLength?: number;
  onInput: (value: string) => void;
  onKeyDown?: (event: KeyboardEvent) => void;
}

export interface TextareaProps extends InputBase {
  value: string;
  rows?: number;
  onInput: (value: string) => void;
}

export interface CheckboxProps extends InputBase {
  checked: boolean;
  onChange: (checked: boolean) => void;
}

/** A switch (`role="switch"`): a setting that applies at once. */
export interface SwitchProps extends InputBase {
  checked: boolean;
  onChange: (checked: boolean) => void;
}

/** Yes, no, or any (a filter of a boolean). */
export interface TriStateProps extends InputBase {
  value: boolean | null;
  labels?: { yes: string; no: string; any: string };
  onChange: (value: boolean | null) => void;
}

export interface SelectOption {
  value: string;
  label: string;
  description?: string | null;
  /** The records that the option finds (a facet count), shown apart from the label. */
  count?: number;
}

export interface SelectProps extends InputBase {
  options: SelectOption[];
  value: string | null;
  prompt?: string;
  onChange: (value: string | null) => void;
}

/** Several values of a short list: a group of checkboxes. */
export interface CheckboxGroupProps extends InputBase {
  options: SelectOption[];
  value: string[];
  onChange: (value: string[]) => void;
}

/** Several values of a longer list: a listbox with `aria-multiselectable`. */
export interface ListboxProps extends InputBase {
  options: SelectOption[];
  value: string[];
  onChange: (value: string[]) => void;
}

export interface ComboboxOption {
  value: string;
  label: string;
}

/**
 * A searchable select (`role="combobox"` and a listbox). Single: one value.
 * Multiple: the selected values as chips with remove buttons, Backspace in
 * an empty search removes the last one, the listbox stays open and is
 * `aria-multiselectable`. Free text: the typed text is the value, the
 * options are suggestions.
 */
export interface ComboboxProps extends InputBase {
  multiple?: boolean;
  freeText?: boolean;
  /** The selected values with their labels. */
  selected: ComboboxOption[];
  /** The search: called with the typed text (debounced by the component). */
  search: (text: string) => Promise<ComboboxOption[]>;
  placeholder?: string;
  onChange: (selected: ComboboxOption[]) => void;
}

/** A date (`2026-11-22`). */
export interface DateInputProps extends InputBase {
  /** The value of the native input (`2026-11-22`), or an empty string. */
  value: string;
  min?: string;
  max?: string;
  onInput: (value: string) => void;
}

/** A time of day (`09:30`), by the minute. */
export interface TimeInputProps extends InputBase {
  /** The value of the native input (`09:30`), or an empty string. */
  value: string;
  min?: string;
  max?: string;
  onInput: (value: string) => void;
}

/** A date and a time of day (`2026-11-22T09:30`, a native `datetime-local` input). */
export interface DateTimeInputProps extends InputBase {
  /**
   * The value: a UTC instant (`2026-11-22T08:30:00Z`), or with `kind:
   * 'naive'` a naive date-time (`2026-11-22T09:30:00`); an empty string for
   * none. The input shows the wall time of an instant in `timeZone`, else
   * the page's zone (the `LocaleProvider`'s).
   */
  value: string;
  /** `instant` (the default): a UTC instant shown in the zone; `naive`: a date-time shown as written. */
  kind?: 'instant' | 'naive';
  /** The IANA zone of the wall time; its name shows beside the input. Default: the page's zone. */
  timeZone?: string;
  /** Wall times, such as `2026-11-22T09:30`. */
  min?: string;
  max?: string;
  /** The new value, in UTC (an instant) or naive. */
  onInput: (value: string) => void;
}

/** One value of a few, as radio buttons (`select ... radio? true`). */
export interface RadioGroupProps extends InputBase {
  options: SelectOption[];
  value: string | null;
  /** `horizontal`: the options in a row that wraps (short labels). Default `vertical`. */
  orientation?: Orientation;
  onChange: (value: string) => void;
}

/** The unit of a `DurationInput`. */
export type DurationUnit = 'minute' | 'hour' | 'day' | 'week' | 'month' | 'year';

/** A duration (an `:interval` field): a whole number and a unit. */
export interface DurationInputProps extends InputBase {
  /** The value: an ISO 8601 duration (`PT90M`, `P3D`), or an empty string. */
  value: string;
  /** The units to pick from. Default: minute, hour, day (and the value's unit). */
  units?: DurationUnit[];
  /** The new value, as ISO 8601 (an empty string when the number is empty). */
  onChange: (value: string) => void;
}

export interface FileInputProps extends InputBase {
  multiple?: boolean;
  accept?: string;
  files: File[];
  onChange: (files: File[]) => void;
}

/** A fieldset with one legend: a compound, a group of inputs. */
export interface FieldsetProps {
  legend: string;
  description?: JSX.Element;
  hideLegend?: boolean;
  errors?: string[];
  children: JSX.Element;
}

// Data -------------------------------------------------------------------------

export interface SelectionProps {
  /** The accessible name of the checkbox of a record ("Select B-2026-044"). */
  label: (id: string) => string;
  selected: Set<string>;
  onToggle: (id: string) => void;
  /** The header checkbox: select the page. */
  onToggleAll?: () => void;
  allSelected?: boolean;
  someSelected?: boolean;
  /**
   * More records match the filter and the search than the page shows: once
   * the page is selected, the component offers "Select all matching", which
   * calls `onSelectAllMatching`.
   */
  moreMatching?: boolean;
  /** The number of matching records on every page, which the offer names (`null`: unknown). */
  matchingCount?: number | null;
  /** Every matching record is selected, not only the page's: the component says so. */
  allMatching?: boolean;
  onSelectAllMatching?: () => void;
}

/** Drag handles and their keyboard alternative. */
export interface ReorderProps {
  enabled: boolean;
  /** Why the handles are disabled ("Sort by position to reorder"). */
  disabledReason?: string;
  /** A button that turns them on (sets the sort). */
  onEnable?: () => void;
  /** The accessible name of a handle ("Move Citra"). */
  handleLabel: (id: string) => string;
  /** A drop, or a keyboard move: before or after a record, or the end. */
  onMove: (id: string, target: string | null, position: 'before' | 'after' | 'last') => void;
}

export interface DataTableColumn<T> {
  id: string;
  header: JSX.Element;
  /** The plain text of the header, for the accessible names. */
  headerText: string;
  cell: (row: T) => JSX.Element;
  sortable?: boolean;
  /** The sort of the column: its direction and its position in a multi-sort. */
  sort?: { direction: 'asc' | 'desc'; position: number; nils?: 'first' | 'last' } | null;
  align?: 'start' | 'end' | 'center';
  size?: Size;
  /** Clip a long text to one line. */
  clip?: boolean;
  /** The cell starts an inline edit (Enter or F2 in a grid). */
  editable?: boolean;
  /**
   * A sensitive column: its cells show dots instead of the value, except in
   * the rows whose `revealed` names the column. With `onReveal`, each masked
   * cell has a Show button.
   */
  masked?: boolean;
}

/**
 * A `<table>`, or `role="grid"` with the arrow keys when the cells have
 * inline edits. `aria-sort` on the sorted header; a sortable header is a
 * button. Shift+click adds a column to the sort; Ctrl/Cmd+click cycles where
 * the `nil` values go.
 */
export interface DataTableProps<T> {
  label: string;
  columns: DataTableColumn<T>[];
  rows: T[];
  rowId: (row: T) => string;
  rowLabel: (row: T) => string;
  onSort?: (column: string, modifiers: { multiple: boolean; toggleNil: boolean }) => void;
  onActivate?: (row: T) => void;
  /** The actions at the end of each row. */
  rowActions?: (row: T) => JSX.Element;
  /** The column ids that show, in order (the column menu changes them). */
  visibleColumns?: string[];
  onVisibleColumns?: (ids: string[]) => void;
  selection?: SelectionProps;
  reorder?: ReorderProps;
  grid?: boolean;
  /** Start the inline edit of a cell. */
  onEditCell?: (row: T, column: string) => void;
  /**
   * The cells in edit mode: the editor of the cell of `row` and `column`
   * (an inline form, which replaces the cell), or `null` for a cell that
   * shows its value. A cell is in edit mode while this gives an element:
   * when the editor opens, the focus moves to its first control; when it
   * closes, back to the cell. `onEditCell` asks to open one (Enter, F2, a
   * double click).
   */
  editor?: (row: T, column: string) => JSX.Element | null;
  /** A row of inputs above the rows (a new row). */
  newRow?: JSX.Element;
  /** The decoration of a row (presence, a state). */
  rowMeta?: (row: T) => JSX.Element;
  /** The `masked` columns that show their value in a row (revealed, or with no value to hide). */
  revealed?: (row: T) => string[];
  /** Show on a masked cell: add the column to the row's `revealed`. */
  onReveal?: (row: T, column: string) => void;
  /**
   * The details of a row (a related list), in a row of its own below it
   * while `expanded(row)`. With `onExpand`, the first cell has a toggle.
   */
  expansion?: (row: T) => JSX.Element;
  expanded?: (row: T) => boolean;
  /** The toggle of a row's details: set `expanded`. */
  onExpand?: (row: T, expanded: boolean) => void;
  busy?: boolean;
}

/** A grid of cards (`<ul>`), with the arrow keys between the cards. The whole card opens it. */
export interface CardGridProps<T> {
  /** The accessible name of the grid, also its hidden heading of level `level`. */
  label: string;
  /**
   * The heading level of the grid (2 by default, a view of a page): the
   * titles of the cards are one level lower. 3 or 4 for a grid inside a
   * section or a dialog.
   */
  level?: 2 | 3 | 4;
  items: T[];
  itemId: (item: T) => string;
  itemLabel: (item: T) => string;
  renderCard: (item: T) => JSX.Element;
  onActivate?: (item: T) => void;
  menu?: (item: T) => MenuItem[];
  meta?: (item: T) => JSX.Element;
  selection?: SelectionProps;
  reorder?: ReorderProps;
  busy?: boolean;
}

/** A list (`<ul>`), one line for each item, with Up and Down. The whole line opens it. */
export interface ListProps<T> {
  label: string;
  items: T[];
  itemId: (item: T) => string;
  itemLabel: (item: T) => string;
  renderItem: (item: T) => JSX.Element;
  onActivate?: (item: T) => void;
  menu?: (item: T) => MenuItem[];
  meta?: (item: T) => JSX.Element;
  selection?: SelectionProps;
  reorder?: ReorderProps;
  busy?: boolean;
}

export interface TreeItem {
  id: string;
  label: string;
  content: JSX.Element;
  /** The item has children, or they are not read yet. */
  expandable: boolean;
  expanded: boolean;
  loading?: boolean;
  /** The item matches the filter; else it shows dim, as an ancestor of a match. */
  dim?: boolean;
  children?: TreeItem[];
  /** More children than the page: Load more in the group. */
  hasMore?: boolean;
  menu?: MenuItem[];
}

/** The ARIA tree pattern: a roving tabindex, the arrow keys, `*`, Home, End. */
export interface TreeViewProps {
  label: string;
  items: TreeItem[];
  hasMore?: boolean;
  onToggle: (id: string, expanded: boolean) => void;
  onExpandSiblings?: (id: string) => void;
  onActivate?: (id: string) => void;
  onLoadMore?: (parent: string | null) => void;
  busy?: boolean;
}

export interface CalendarEvent {
  id: string;
  title: string;
  /** ISO dates (`2026-11-12`) or date-times. */
  start: string;
  /**
   * The last day or the end time; the day of `end` is included (an event
   * from `2026-11-12` to `2026-11-14` shows on three days). `null`: the
   * event is on the day of `start` only.
   */
  end?: string | null;
  allDay: boolean;
  decoration?: Decoration | null;
  /** The accessible name: the fields and the dates. */
  label: string;
  menu?: MenuItem[];
}

/**
 * A calendar with the three periods (a switcher of toggle buttons), Previous,
 * Next, and Today. Month: a grid of weeks with the arrow keys; Week: seven
 * columns; Day: one day. A span covers each of its days, one bar for each
 * week, in the same lane. "+2 more" opens every event of a day.
 */
export interface CalendarProps {
  label: string;
  period: 'day' | 'week' | 'month';
  /** The date of the period (ISO). */
  date: string;
  today: string;
  weekStartsOn: 0 | 1 | 6;
  events: CalendarEvent[];
  onPeriodChange: (period: 'day' | 'week' | 'month') => void;
  onDateChange: (date: string) => void;
  onActivate: (id: string) => void;
  busy?: boolean;
}

export interface GanttRow {
  id: string;
  label: string;
  cells: JSX.Element[];
  start: string | null;
  end: string | null;
  /**
   * The part that is done: a fraction from 0 to 1, or a percent (a value
   * over 1 is read as 0 to 100). Clamped to the range; the bar shows it only
   * when it has an `end`.
   */
  progress?: number | null;
  decoration?: Decoration | null;
  group?: string | null;
  /** The accessible name of the bar: the fields and the dates. */
  barLabel: string;
  menu?: MenuItem[];
}

/**
 * A table at the left and a time scale at the right, with the same rows;
 * groups that collapse; zoom levels and Today; a line for today. A bar is
 * focusable; with `onMove`, Left and Right move it by a unit of the scale and
 * Shift changes its end (and a drag moves or resizes it).
 */
export interface GanttProps {
  label: string;
  columns: string[];
  rows: GanttRow[];
  groups?: { id: string; label: string }[];
  zoom: 'day' | 'week' | 'month';
  today: string;
  /** The first day of the week, which the week zoom marks: 0 Sunday, 1 Monday (the default), 6 Saturday. */
  weekStartsOn?: 0 | 1 | 6;
  onZoom: (zoom: 'day' | 'week' | 'month') => void;
  onRange?: (start: string, end: string) => void;
  onActivate: (id: string) => void;
  /** A move of a bar; a promise settles when the move is done (the bar keeps its place until then). */
  onMove?: (id: string, start: string, end: string | null) => void | Promise<unknown>;
  busy?: boolean;
}

export interface TimelineEvent {
  id: string;
  /** ISO date or date-time. */
  date: string;
  end?: string | null;
  /** A span without an end is open ("since Nov 12"). */
  open?: boolean;
  label: string;
  /**
   * The body of the event. The vertical timeline shows it; the horizontal
   * axis shows `label` only (the Pyro Timeline has no content there yet).
   */
  content: JSX.Element;
  decoration?: Decoration | null;
  menu?: MenuItem[];
}

/**
 * The events in time order. Vertical: a list grouped by day (and month).
 * Horizontal: a time axis that scrolls, with lanes for the overlaps, zoom
 * levels, Today, and the keyboard of the axis.
 */
export interface TimelineProps {
  label: string;
  orientation: 'vertical' | 'horizontal';
  events: TimelineEvent[];
  today: string;
  /** The first day of the week, which the week zoom of a horizontal axis marks: 0 Sunday, 1 Monday (the default), 6 Saturday. */
  weekStartsOn?: 0 | 1 | 6;
  onActivate: (id: string) => void;
  hasMore?: boolean;
  onLoadMore?: () => void;
  /** The visible range of a horizontal axis changed. */
  onRange?: (start: string, end: string) => void;
  busy?: boolean;
}

export interface KanbanCard {
  id: string;
  label: string;
  content: JSX.Element;
  menu?: MenuItem[];
  meta?: JSX.Element;
  /** Other users who move the card now (they picked it up): the card shows it. */
  movingBy?: UserSummary[];
  /**
   * A counter of the moves of the card by others (a realtime change): a new
   * value flashes the card at its new place. The board flashes a drop of
   * its own user itself.
   */
  moved?: number;
}

export interface KanbanLane {
  id: string;
  label: string;
  count?: number | null;
  decoration?: Decoration | null;
  cards: KanbanCard[];
  hasMore?: boolean;
  loading?: boolean;
  /** The controls of the lane (Edit, Delete, Move left, Move right). */
  menu?: MenuItem[];
  /**
   * The lane moves (with `onMoveLane`): a grip in its header ("Move lane
   * Review"), a drag of the header, and Move left and Move right in its menu.
   */
  movable?: boolean;
  /** The lane is being renamed in place. */
  editing?: boolean;
}

/**
 * Lanes side by side; each a list labelled by its header. A card moves by
 * drag and drop, and by the keyboard (Space picks it up, the arrows move it
 * in its lane and between the lanes, Space drops it, Escape cancels); the
 * component announces each step.
 */
export interface KanbanBoardProps {
  label: string;
  lanes: KanbanLane[];
  onActivate: (id: string) => void;
  onMoveCard: (card: string, lane: string, target: string | null, position: 'before' | 'after' | 'last') => void;
  onLoadMore: (lane: string) => void;
  /** A lane moved (its grip, a drag of its header, or Move left and Move right): before or after the lane `target`. */
  onMoveLane?: (lane: string, target: string, position: 'before' | 'after') => void;
  /**
   * The page shares the moves (presence): the board sends `onPickUp`,
   * `onPutDown` and `onDropTarget`, and shows `movingBy` and `remoteDrops`.
   * Off, it sends and shows none of them.
   */
  presence?: boolean;
  /** The text beside the initials of the user who moves a card (`movingBy`), such as "Moving"; without it, the initials only. */
  movingLabel?: string;
  /** A card is picked up (a drag starts, or Space): the presence of the move. */
  onPickUp?: (card: string) => void;
  /** The card picked up is put down (a drop, a cancel). */
  onPutDown?: (card: string) => void;
  /** The drop target of the card picked up changed (`null`: over no target). */
  onDropTarget?: (card: string, drop: { lane: string; target: string | null; position: 'before' | 'after' | 'last' } | null) => void;
  /** The drop targets of the cards that other users move: the board shows each with the name of its user. */
  remoteDrops?: { card: string; lane: string; target: string | null; position: 'before' | 'after' | 'last'; user: UserSummary }[];
  /** The Add lane control after the last lane. */
  onAddLane?: (name: string) => void;
  onRenameLane?: (lane: string, name: string) => void;
  onCancelRename?: () => void;
  busy?: boolean;
  /**
   * `horizontal` (the default): the lanes side by side, the cards top to
   * bottom. `vertical`: the lanes stacked as rows, the cards left to right
   * (Left and Right move a card in its lane, Up and Down to the next lane).
   */
  orientation?: Orientation;
}

export interface PaginationProps {
  /** "1–25 of 112". */
  info: string;
  page?: number;
  pageCount?: number | null;
  hasPrevious: boolean;
  hasNext: boolean;
  onPrevious: () => void;
  onNext: () => void;
  onPage?: (page: number) => void;
  pageSize: number;
  pageSizes: number[];
  onPageSize: (size: number) => void;
  /** "Load more" in place of the page controls. */
  loadMore?: boolean;
}

/** The steps of a form, or the states of a workflow: `Step` children. */
export interface StepsProps {
  label: string;
  /** Makes a complete step a button that sends its id. */
  onSelect?: (id: string) => void;
  /** `vertical`: the steps top to bottom. Default `horizontal`. */
  orientation?: Orientation;
  /** The steps: `Step` components. */
  children: JSX.Element;
}

/** One step of a form in `Steps`, or one state of a workflow. Its children are its label. */
export interface StepProps {
  id: string;
  status: 'complete' | 'current' | 'upcoming' | 'error' | 'skipped';
  /** A short text under the label: what the step asks for. */
  description?: string | null;
  /** The user may skip the step (it has no required input): it says "Optional". */
  optional?: boolean;
  children: JSX.Element;
}

export interface HistoryEntry {
  id: string;
  time: string;
  actor?: string | null;
  text: string;
}

export interface AttachmentFile {
  id: string;
  name: string;
  size?: number | null;
  contentType?: string | null;
  url?: string | null;
}

export interface AttachmentListProps {
  label: string;
  files: AttachmentFile[];
  onRemove?: (id: string) => void;
  /** The text without files, when it is not the library's. */
  emptyText?: string;
}

// Filters ----------------------------------------------------------------------

export interface FilterChipItem {
  id: string;
  /** "Status is Fermenting". */
  label: string;
  /** A group chip ("2 conditions"): it opens the advanced view. */
  group?: boolean;
  error?: string | null;
  href?: string | null;
  onEdit?: (anchor: HTMLElement) => void;
  onRemove: () => void;
}

export interface QuickChip {
  id: string;
  label: string;
  active: boolean;
  onSelect: (anchor: HTMLElement) => void;
}

/**
 * The filter bar of a list (a `search` landmark "Filters"): the chips, the
 * quick chips of the searches, + Filter, Clear all, the presets, the sort,
 * and Advanced. After a chip is removed, the focus goes to the next chip,
 * else to + Filter.
 */
export interface FilterBarProps {
  chips: FilterChipItem[];
  quick: QuickChip[];
  onAdd: (anchor: HTMLElement) => void;
  onClearAll?: () => void;
  onAdvanced?: () => void;
  presets?: JSX.Element;
  sort?: JSX.Element;
  extra?: JSX.Element;
}

export interface FilterField {
  key: string;
  label: string;
  /** `enum`, `boolean`, `date`, `datetime`, `time`, `integer`, `float`, `decimal`, `relationship`, or text. */
  type: string;
  /** The choices of an enum; for a relationship, records with known labels (the chosen ones). */
  options?: SelectOption[];
}

export interface FilterOperator {
  id: string;
  label: string;
  /** The operator takes no value (`is empty`). */
  valueless?: boolean;
  /** The value is a list (`is any of`). */
  multiple?: boolean;
}

/** The records of a relationship field for a typed text (`options` of PyroManiac). */
export type FilterSearch = (field: FilterField, text: string) => Promise<SelectOption[]>;

/**
 * The value input of one condition, for the type of its field (`enum`,
 * `boolean`, a date or time, a number, `relationship`, text) and its
 * operator (`multiple`). It renders the Pyro inputs; `value` is read
 * reactively, and the input keeps its focus while the value changes.
 */
export interface ValueInputProps {
  id?: string;
  field: FilterField;
  operator: FilterOperator;
  value: unknown;
  /** The accessible name of the input, such as "Value of Status". */
  label: string;
  /** A text, a number, a boolean, or a list with `operator.multiple`. */
  onChange: (value: unknown) => void;
  /** The search of a relationship field. Without it, only `field.options` are offered. */
  search?: (text: string) => Promise<SelectOption[]>;
}

/** The editor of one predicate: the field (a searchable list), the operator, and the value. */
export interface FilterEditorProps {
  fields: FilterField[];
  operators: (field: FilterField) => FilterOperator[];
  /** The predicate being edited, or a new one. */
  value?: { field: string; operator: string; value: unknown } | null;
  /** The search of the relationship fields (`type: 'relationship'`). */
  search?: FilterSearch;
  error?: string | null;
  /** The field of the condition, when the editor opens and each time the user picks another (null: none). */
  onField?: (field: string | null) => void;
  onApply: (value: { field: string; operator: string; value: unknown }) => void;
  onCancel: () => void;
}

export interface FilterBuilderRow {
  kind: 'row';
  id: string;
  field: string | null;
  operator: string | null;
  value: unknown;
  error?: string | null;
}

export interface FilterBuilderGroup {
  kind: 'group';
  id: string;
  /**
   * All of (and), Any of (or). `negated`: None of (or), or Not all of (and;
   * the mode is offered only for a group that already has it, such as a
   * filter from a URL).
   */
  operator: 'and' | 'or';
  negated: boolean;
  children: (FilterBuilderRow | FilterBuilderGroup)[];
}

/** The advanced view: rows and nested groups. */
export interface FilterBuilderProps {
  fields: FilterField[];
  operators: (field: FilterField) => FilterOperator[];
  /** The search of the relationship fields (`type: 'relationship'`). */
  search?: FilterSearch;
  value: FilterBuilderGroup;
  onChange: (value: FilterBuilderGroup) => void;
  onApply: () => void;
  onCancel: () => void;
  error?: string | null;
  /** The presets controls (Save, Update, Delete, Share). */
  presets?: JSX.Element;
}

export interface SortItem {
  key: string;
  direction: 'asc' | 'desc';
  /** Where the empty values go; none: the direction's default (last ascending, first descending). */
  nils?: 'first' | 'last';
}

/** A sort menu: the fields, a direction for each, + Then by, and Manual order. */
export interface SortMenuProps {
  fields: { key: string; label: string }[];
  value: SortItem[];
  onChange: (value: SortItem[]) => void;
  manualOrder?: { active: boolean; onSelect: () => void };
}

export interface PresetItem {
  id: string;
  name: string;
  active: boolean;
  changed?: boolean;
  shared?: boolean;
  owner?: string | null;
  canChange?: boolean;
  canShare?: boolean;
}

/**
 * The menu of the presets, and their Save, Update, Rename, Delete, and
 * Share. The presets are data here; the Pyro adapter renders them as
 * `preset_group` and `preset` children, and the trigger names the active one.
 */
export interface PresetMenuProps {
  presets: PresetItem[];
  sharedPresets?: PresetItem[];
  onApply: (id: string) => void;
  onSave?: (name: string, options: { interactive: boolean; shared: boolean }) => void;
  onUpdate?: (id: string) => void;
  onRename?: (id: string, name: string) => void;
  onDelete?: (id: string) => void;
  /**
   * The question before a delete (`delete_preset_confirm` of the page), or
   * `null`: the delete runs at once. The component never adds its own.
   */
  deleteConfirm?: string | null;
  onShare?: (id: string, shared: boolean) => void;
  canShare?: boolean;
}

// Shell ---------------------------------------------------------------------------

/**
 * The frame of the app: a "Skip to content" link, the brand and the menu (a
 * sidebar, or a bar above the header), a header, and the page as `<main>`.
 * On a phone (40rem or less) the menu is a drawer at the start side behind
 * a menu button; the component opens and closes it (a link of the menu,
 * Escape, the backdrop, and a wider window close it).
 */
export interface AppShellProps {
  /** `sidebar` (the default): the brand and the menu at the start side. `top_bar`: a bar above the header (give the `NavMenu` `orientation="horizontal"` too). */
  layout?: 'sidebar' | 'top_bar';
  /** The logo or the name of the app. */
  brand?: JSX.Element;
  /** The menu of the app, such as a `NavMenu`. */
  nav?: JSX.Element;
  /** The start of the header: a search, the title of the page. */
  headerStart?: JSX.Element;
  /** The end of the header: the user's menu, the preferences. */
  headerEnd?: JSX.Element;
  /** The page: the content of `<main>`. */
  children: JSX.Element;
}

/** The menu: a `nav` landmark with its label, groups that open, the current item. */
export interface NavMenuProps {
  label: string;
  /** A press on a link that is not external; `preventDefault` on the event routes it in the app. */
  onNavigate?: (href: string, event: MouseEvent) => void;
  /** `vertical` (the default): a sidebar. `horizontal`: a bar, its groups are menus. */
  orientation?: Orientation;
  /** The entries: `NavItem` and `NavGroup` components. */
  children: JSX.Element;
}

/** A link of a `NavMenu` or a `NavGroup`. Its children are its label. */
export interface NavItemProps {
  href: string;
  external?: boolean;
  icon?: IconName | null;
  image?: string | null;
  imageAlt?: string | null;
  decoration?: Decoration | null;
  current?: boolean;
  /** A count badge after the label (`count` of a navigation item); nil: none. */
  count?: number | null;
  /** What the count counts ("late"). */
  countLabel?: string | null;
  /** The decoration of the count. */
  countDecoration?: Decoration | null;
  children: JSX.Element;
}

/** A group of a `NavMenu`: a disclosure in a sidebar, a drop-down in a bar. Its children are its entries. */
export interface NavGroupProps {
  id: string;
  label: string;
  icon?: IconName | null;
  image?: string | null;
  imageAlt?: string | null;
  decoration?: Decoration | null;
  open: boolean;
  onToggle: (open: boolean) => void;
  children: JSX.Element;
}

/**
 * The command palette: a modal dialog with a combobox and a grouped
 * listbox. The results are its children: `CommandGroup`s of
 * `CommandItem`s (or items without a group). New results make the first
 * item active.
 */
export interface CommandPaletteProps {
  open: boolean;
  label: string;
  placeholder: string;
  query: string;
  onQuery: (query: string) => void;
  /** The user chose an item: its `id`. */
  onRun: (id: string) => void;
  /** Escape or a press outside, with the reason. */
  onClose: (reason: 'escape' | 'outside') => void;
  /** The results: `CommandGroup` or `CommandItem` components. */
  children?: JSX.Element;
  /** The content of a command that renders its own content in the palette. */
  content?: JSX.Element;
}

/** A group of the results of a `CommandPalette`; its children are `CommandItem`s. */
export interface CommandGroupProps {
  label: string;
  children: JSX.Element;
}

/** A result of a `CommandPalette`. Its children are its label. */
export interface CommandItemProps {
  id: string;
  description?: string | null;
  icon?: IconName | null;
  /** An external target: the item says that it opens in a new tab. */
  external?: boolean;
  children: JSX.Element;
}

// The registry ---------------------------------------------------------------------

export interface PyroComponents {
  Button: Component<ButtonProps>;
  IconButton: Component<IconButtonProps>;
  Link: Component<LinkProps>;
  Icon: Component<IconProps>;
  Badge: Component<BadgeProps>;
  Decorated: Component<DecoratedProps>;
  Avatar: Component<AvatarProps>;
  AvatarStack: Component<AvatarStackProps>;
  Spinner: Component<SpinnerProps>;
  Skeleton: Component<SkeletonProps>;
  VisuallyHidden: Component<VisuallyHiddenProps>;
  LiveRegion: Component<LiveRegionProps>;
  Tooltip: Component<TooltipProps>;
  Progress: Component<ProgressProps>;
  Time: Component<TimeProps>;
  AttachmentBadge: Component<AttachmentBadgeProps>;
  EmptyState: Component<EmptyStateProps>;
  ErrorState: Component<ErrorStateProps>;
  Notice: Component<NoticeProps>;
  Dialog: Component<DialogProps>;
  Drawer: Component<DrawerProps>;
  ConfirmDialog: Component<ConfirmDialogProps>;
  Popover: Component<PopoverProps>;
  Menu: Component<MenuProps>;
  MenuItem: Component<MenuItemProps>;
  MenuGroup: Component<MenuGroupProps>;
  MenuSeparator: Component<MenuSeparatorProps>;
  PageHeader: Component<PageHeaderProps>;
  PageFrame: Component<PageFrameProps>;
  Tabs: Component<TabsProps>;
  Tab: Component<TabProps>;
  Section: Component<SectionProps>;
  FormGrid: Component<FormGridProps>;
  FormItem: Component<FormItemProps>;
  Row: Component<RowProps>;
  Toolbar: Component<ToolbarProps>;
  Value: Component<ValueProps>;
  TextInput: Component<TextInputProps>;
  Textarea: Component<TextareaProps>;
  Checkbox: Component<CheckboxProps>;
  Switch: Component<SwitchProps>;
  TriState: Component<TriStateProps>;
  Select: Component<SelectProps>;
  CheckboxGroup: Component<CheckboxGroupProps>;
  Listbox: Component<ListboxProps>;
  Combobox: Component<ComboboxProps>;
  DateInput: Component<DateInputProps>;
  TimeInput: Component<TimeInputProps>;
  DateTimeInput: Component<DateTimeInputProps>;
  RadioGroup: Component<RadioGroupProps>;
  DurationInput: Component<DurationInputProps>;
  FileInput: Component<FileInputProps>;
  Fieldset: Component<FieldsetProps>;
  // Solid components are not generic in their props at the registry: the
  // callers give them rows of records.
  DataTable: Component<DataTableProps<any>>;
  CardGrid: Component<CardGridProps<any>>;
  List: Component<ListProps<any>>;
  TreeView: Component<TreeViewProps>;
  Calendar: Component<CalendarProps>;
  Gantt: Component<GanttProps>;
  Timeline: Component<TimelineProps>;
  KanbanBoard: Component<KanbanBoardProps>;
  Pagination: Component<PaginationProps>;
  Steps: Component<StepsProps>;
  Step: Component<StepProps>;
  AttachmentList: Component<AttachmentListProps>;
  FilterBar: Component<FilterBarProps>;
  FilterEditor: Component<FilterEditorProps>;
  ValueInput: Component<ValueInputProps>;
  FilterBuilder: Component<FilterBuilderProps>;
  SortMenu: Component<SortMenuProps>;
  PresetMenu: Component<PresetMenuProps>;
  AppShell: Component<AppShellProps>;
  NavMenu: Component<NavMenuProps>;
  NavItem: Component<NavItemProps>;
  NavGroup: Component<NavGroupProps>;
  CommandPalette: Component<CommandPaletteProps>;
  CommandGroup: Component<CommandGroupProps>;
  CommandItem: Component<CommandItemProps>;
  /** Shows a toast. */
  toast: (options: ToastOptions) => void;
}
