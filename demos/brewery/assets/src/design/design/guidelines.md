# Design guidelines of design.json

## Color roles

- `neutral`: Gray colors for most surfaces, text and borders. Use neutral for content and chrome. It is the default role of every intent-free part.
- `primary`: The brand color for the main action of a region. Use primary through the `confirm` intent. Do not use it for decoration.
- `danger`: Red colors for destructive actions and errors. Use danger through the `destroy` intent and for error text only.
- `success`: Green colors for a task that is done or a value that is good. Use success as a decoration, for a saved record or a passed check.
- `warning`: Amber colors for a value that needs attention. Use warning as a decoration. Do not use it for errors; use danger.
- `info`: Blue colors for a neutral note. Use info as a decoration, for a hint or a status with no risk.
- `chart-1`: The 1st color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-2`: The 2nd color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-3`: The 3rd color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-4`: The 4th color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-5`: The 5th color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-6`: The 6th color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-7`: The 7th color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.
- `chart-8`: The 8th color of a chart's categories. Use the chart roles only in charts, in order, one for each series or group: `accent` for the odd ones and `contrast_muted` for the even ones, so neighbors differ in lightness as well as hue.

## Themes

- `light`: The light theme. Set `data-pyro-theme="light"` on a region to use it. With no attribute, the platform's color scheme picks light or dark.
- `dark`: The dark theme. Set `data-pyro-theme="dark"` on a region to use it. With no attribute, the platform's color scheme picks light or dark.

## Intents

- `neutral`: An action with no special meaning. Use it for most actions, such as Cancel or Close.
- `confirm`: The main action that moves a task forward. Use it for Save, Create or Submit. Use one confirm action for each region.
- `destroy`: An action that removes data. Use it for Delete. Ask the user to confirm before you run it.

## Concepts

- `control`: An element that starts an action. Use solid for the main action of a region and ghost for toolbars. A part that acts like a button, such as a close button or a tab, takes the concept with a fixed variant (`:concept={control(:ghost)}`) and no prop. Pick a size with `size`; a component that changes a size property sets its private property, such as `--_control-padding-inline: 0` for an icon-only button.
- `field`: A box that holds user input. Use it for every input: text inputs, text areas, selects, comboboxes and date and file inputs. Pick a size with `size`. Its states follow the control: `aria-invalid` (a danger border, on the part or an input inside it), `readonly` or `aria-readonly`, and `disabled` or `aria-disabled`.
- `status`: The look of a state: the colors of its role, an icon and a hidden prefix. Badges, decorated values and notices use it, so a state is never shown by color only. Map a variant to another role to change its colors.
- `mark`: The text color of a state, with its accent for a dot or an icon. Decorated values use it: the state shows in the text, not in a fill. Its variants have the names of the status variants, whose icons and prefixes they use.

## Ladder steps

Every role has these steps.

- `surface`: The page and the default background of every region. Text in `contrast` and `contrast_muted` is readable on it.
- `zebra`: The fill of every other row of a table or a list. Keep it close to `surface`: it groups rows, it does not mark them.
- `subtle`: A quiet fill behind content, such as a badge, a code block or the current item of a menu.
- `muted`: A fill that sets a region apart, such as a header row, a track or a well.
- `hover`: The fill of an item under the pointer.
- `active`: The fill of an item while the pointer presses it.
- `selected`: The fill of a selected, pressed or expanded item. The concept states `pressed`, `selected` and `expanded` use it.
- `selected-hover`: The fill of a selected item under the pointer.
- `accent`: Borders, focus rings and strong marks, such as a dot or a progress bar. It meets 3:1 on `surface`, the minimum for a mark that is not text.
- `contrast`: Body text, and the fill of a solid control. It meets 4.5:1 on every fill step.
- `contrast-muted`: Secondary text, such as a description, a caption or a placeholder. It meets 4.5:1 on `surface`. Do not put it on a dark fill.

- `Separated: surface, zebra, hover, muted, selected, selected-hover`: The fills of rows and items, which show together in a table or a list.
- `Separated: surface, subtle, hover, active`: The fills of controls, which show together in a toolbar or a menu.
- `Tinted: zebra, subtle, muted, hover, active, selected, selected-hover`: The fill steps of every role, drawn as its accent over the surface, so a colored fill keeps the lightness of the gray one.

## Scales

### border-width

The widths of borders and outlines.

- `--border-width(control)`: The border of controls, fields and containers. (`1px`)
- `--border-width(strong)`: A strong border or mark, such as a current tab or a drop line. (`2px`)

### duration

The durations of transitions and animations.

- `--duration(fast)`: Small changes, such as a hover fill. (`120ms`)
- `--duration(base)`: Most transitions, such as a panel that opens. (`200ms`)
- `--duration(slow)`: Large movements, such as a drawer or a toast that slides in. (`320ms`)

### easing

The easing curves of transitions and animations.

- `--easing(standard)`: The easing of every transition: a quick start and a soft end. (`cubic-bezier(0.2, 0, 0, 1)`)

### font-size

The font sizes of text, controls and headings.

- `--font-size(body)`: The size of body text. It grows with the viewport. (`clamp(0.95rem, calc(0.9167rem + 0.1667vw), 1.05rem)`)
- `--font-size(control)`: The text of controls and fields. (`0.875rem`)
- `--font-size(small)`: Small text, such as a small control, a badge or a table cell. (`0.8125rem`)
- `--font-size(caption)`: The smallest text, such as a caption, a count or a key. (`0.75rem`)
- `--font-size(title)`: The title of a page. (`1.625rem`)
- `--font-size(heading)`: The heading of a section, and the title of a page on a phone. (`1.25rem`)
- `--font-size(heading-sm)`: A small heading, such as the title of a card, a dialog or an empty state. (`1.125rem`)
- `--font-size(heading-xs)`: The smallest heading, such as a nested section. (`1rem`)

### font-weight

The font weights. Use these four steps, not numbers.

- `--font-weight(regular)`: Body text. (`400`)
- `--font-weight(medium)`: Text that stands out a little, such as a control label or a selected option. (`500`)
- `--font-weight(strong)`: Labels and emphasis, such as a table header or a current item. (`600`)
- `--font-weight(heading)`: Headings and titles. (`650`)

### inset

The inline padding of controls and fields.

- `--inset(control)`: The inline padding of a control or a field. (`0.75rem`)
- `--inset(control-sm)`: The inline padding of a small control or field. (`0.5rem`)

### line-height

The line heights.

- `--line-height(body)`: The line height of body text. (`1.5`)
- `--line-height(control)`: The line height of single-line controls. (`1`)

### radius

The corner radii.

- `--radius(small)`: The radius of small parts, such as a chip, a key or a tag. (`0.1875rem`)
- `--radius(control)`: The radius of controls and fields. (`0.375rem`)
- `--radius(container)`: The radius of containers, such as a card, a dialog or a menu. (`0.75rem`)
- `--radius(pill)`: A fully round end, for pills, avatars and toggles. (`calc(infinity * 1px)`)

### shadow

The shadows of elements that float over the page.

- `--shadow(floating)`: The shadow of a menu, a popover, a dialog or a toast. (`0 4px 16px 0 oklab(from var(--pyro-color-neutral-contrast) l a b / 0.18)`)

### size

The sizes of controls, icons, avatars, floating panels and form tracks. The density mode scales them.

- `--size(control)`: The block size of a control or a field. (`2.25rem`)
- `--size(control-sm)`: The block size of a small control, in a dense row such as a table or a toolbar. (`1.875rem`)
- `--size(control-lg)`: The block size of a large control, for touch-first layouts. (`2.75rem`)
- `--size(icon-sm)`: A small icon, in small controls and badges. (`0.875rem`)
- `--size(icon)`: The size of an icon next to text. (`1.125rem`)
- `--size(icon-lg)`: A large icon, such as the art of an empty state. (`1.5rem`)
- `--size(icon-tile)`: The most size of the square tile of an icon that grows with the content beside it, such as a metric's. (`6rem`)
- `--size(avatar-sm)`: A small avatar, in a list or a table row. (`1.5rem`)
- `--size(avatar)`: The size of an avatar. (`2rem`)
- `--size(menu)`: The width of a floating menu. (`14rem`)
- `--size(popover)`: The width of a popover. (`22rem`)
- `--size(track-code)`: The track of a form item that holds a code or a number. (`8rem`)
- `--size(track-term)`: The track of a form item that holds a word, a date or a status. (`11rem`)
- `--size(track-name)`: The track of a form item that holds a name or a title. (`16rem`)
- `--size(track-phrase)`: The track of a form item that holds a short sentence. (`26rem`)
- `--size(app-header)`: The block size of an app's header bar, and of its top bar. (`3.5rem`)
- `--size(palette)`: The most block size of a command palette, which scrolls its results beyond it. (`36rem`)

### space

The steps of space between and inside elements, as multiples of the base. `--space(4)` is 4 times the base.

- `--space(0)`: (`0rem`)
- `--space(1)`: (`0.25rem`)
- `--space(2)`: (`0.5rem`)
- `--space(3)`: (`0.75rem`)
- `--space(4)`: (`1rem`)
- `--space(5)`: (`1.25rem`)
- `--space(6)`: (`1.5rem`)
- `--space(8)`: (`2rem`)
- `--space(12)`: (`3rem`)
- `--space(16)`: (`4rem`)

### width

The widths of dialogs, pages, columns of text and lanes. The density mode does not change them.

- `--width(tile)`: The least width of a small tile of a dashboard grid, such as a metric. (`10.5rem`)
- `--width(panel)`: The least width of a tile of a dashboard grid that holds a chart. (`22rem`)
- `--width(panel-wide)`: The least width of a wide tile of a dashboard grid, such as a short table. (`30rem`)
- `--width(code)`: The track of a code in a form grid, such as a batch number. (`8rem`)
- `--width(term)`: The track of a term in a form grid, such as a status or a date. (`12rem`)
- `--width(name)`: The track of a name in a form grid, such as a person or a product. (`16rem`)
- `--width(phrase)`: The track of a phrase in a form grid, such as an address. (`24rem`)
- `--width(dialog-sm)`: A small dialog, such as a confirmation. (`26rem`)
- `--width(dialog-md)`: The width of a dialog. (`36rem`)
- `--width(dialog-lg)`: A large dialog, such as a form with two columns. (`52rem`)
- `--width(dialog-xl)`: The largest dialog, such as a record. (`68rem`)
- `--width(drawer)`: The width of a drawer. (`44rem`)
- `--width(palette)`: The width of a command palette. (`36rem`)
- `--width(page-record)`: The width of a record page. (`72rem`)
- `--width(page-form)`: The width of a form page, so the lines of a form stay short. (`48rem`)
- `--width(prose)`: The width of a text column, for lines that read well. (`70ch`)
- `--width(lane)`: The width of a lane of a board. (`18rem`)
- `--width(sidebar)`: The width of an app's sidebar, with its brand and its menu. (`15rem`)

### z

The stacking levels for what DOM order and the top layer do not cover.

- `--z(raised)`: A part over its siblings in the same component, such as a dragged card or a hovered bar. (`1`)
- `--z(sticky)`: A sticky header row or column over the scrolled content. (`2`)
- `--z(sticky-top)`: A sticky part over the other sticky parts, such as the corner cell where a sticky header row and a sticky column meet, or an app's top bar over a sticky header. (`3`)
- `--z(popover)`: A panel that floats over the page outside the top layer. (`1000`)

## Concept sizes

- `control md`: The size of a control. Use it for most controls.
- `control sm`: A small control. Use it in dense rows, such as a table, a toolbar or a chip.
- `field md`: The size of a field. Use it for most fields.
- `field sm`: A small field. Use it in dense rows, such as a filter bar or a table cell.

## Icons

The names that `icon` props take. An unknown name is a compile error.

- `alert`:
- `arrow-left`:
- `arrow-right`:
- `beer`:
- `board`:
- `book`:
- `box`:
- `calendar`:
- `chart`:
- `check`:
- `check-circle`:
- `chevron-down`:
- `chevron-left`:
- `chevron-right`:
- `chevron-up`:
- `chevrons-left`:
- `chevrons-right`:
- `circle-half`:
- `clipboard`:
- `clock`:
- `columns`:
- `command`:
- `contrast`:
- `copy`:
- `download`:
- `droplet`:
- `edit`:
- `external`:
- `eye`:
- `file`:
- `file-csv`:
- `file-spreadsheet`:
- `filter`:
- `flask`:
- `gantt`:
- `grain`:
- `grid`:
- `grip`:
- `home`:
- `hop`:
- `image`:
- `inbox`:
- `info`:
- `layers`:
- `list`:
- `log-out`:
- `menu`:
- `message`:
- `minus`:
- `monitor`:
- `moon`:
- `more`:
- `more-vertical`:
- `package`:
- `paperclip`:
- `plus`:
- `refresh`:
- `rows-2`:
- `rows-3`:
- `search`:
- `settings`:
- `sort`:
- `sort-asc`:
- `sort-desc`:
- `star`:
- `sun`:
- `table`:
- `tag`:
- `tank`:
- `thermometer`:
- `timeline`:
- `trash`:
- `truck`:
- `upload`:
- `user`:
- `users`:
- `warning`:
- `x`:

## Motion

Every component's `motion` reads these public tokens, so a theme sets
the motion of all the components at once: in the design's `motion` (a
role, a duration or an easing of the design), or in any CSS, on the
root or on a region. Unset, each component's own choice applies.

- `--pyro-motion-flash`: The glow of an item that another user moved (a `motion`'s `flash`): the accent step of a role. (unset)
- `--pyro-motion-flash-duration`: The duration of that glow; the glow lasts three times as long. (unset)
- `--pyro-motion-slide-duration`: The duration of the slide of an item to its new place (a `motion`'s `slide`). (unset)
- `--pyro-motion-slide-easing`: The easing of that slide. (unset)

## Contrast

Every pair meets its minimum in every theme and mode; Pyro rejects a
design that does not. The lowest margin is first.

| Theme | Mode | Role | Text | Background | Ratio | Minimum |
| --- | --- | --- | --- | --- | --- | --- |
| light |  | chart-3 | accent | surface | 3.91:1 | 3.00:1 |
| light | contrast: more | chart-3 | accent | surface | 3.91:1 | 3.00:1 |
| light |  | success | accent | surface | 3.91:1 | 3.00:1 |
| light | contrast: more | success | accent | surface | 3.91:1 | 3.00:1 |
| light |  | chart-8 | accent | surface | 4.00:1 | 3.00:1 |
| light | contrast: more | chart-8 | accent | surface | 4.00:1 | 3.00:1 |
| light |  | chart-5 | accent | surface | 4.01:1 | 3.00:1 |
| light | contrast: more | chart-5 | accent | surface | 4.01:1 | 3.00:1 |
| light |  | info | accent | surface | 4.13:1 | 3.00:1 |
| light | contrast: more | info | accent | surface | 4.13:1 | 3.00:1 |
| light |  | neutral | accent | surface | 4.16:1 | 3.00:1 |
| light | contrast: more | neutral | accent | surface | 4.16:1 | 3.00:1 |
| light |  | chart-1 | accent | surface | 4.19:1 | 3.00:1 |
| light | contrast: more | chart-1 | accent | surface | 4.19:1 | 3.00:1 |
| light |  | warning | accent | surface | 4.25:1 | 3.00:1 |
| light | contrast: more | warning | accent | surface | 4.25:1 | 3.00:1 |
| light |  | primary | accent | surface | 4.30:1 | 3.00:1 |
| light | contrast: more | primary | accent | surface | 4.30:1 | 3.00:1 |
| light |  | chart-2 | accent | surface | 4.39:1 | 3.00:1 |
| light | contrast: more | chart-2 | accent | surface | 4.39:1 | 3.00:1 |
| light |  | chart-6 | accent | surface | 4.40:1 | 3.00:1 |
| light | contrast: more | chart-6 | accent | surface | 4.40:1 | 3.00:1 |
| light |  | chart-4 | accent | surface | 4.49:1 | 3.00:1 |
| light | contrast: more | chart-4 | accent | surface | 4.49:1 | 3.00:1 |
| light |  | chart-7 | accent | surface | 4.49:1 | 3.00:1 |
| light | contrast: more | chart-7 | accent | surface | 4.49:1 | 3.00:1 |
| light |  | danger | accent | surface | 4.53:1 | 3.00:1 |
| light | contrast: more | danger | accent | surface | 4.53:1 | 3.00:1 |
| dark |  | danger | accent | surface | 5.08:1 | 3.00:1 |
| dark | contrast: more | danger | accent | surface | 5.08:1 | 3.00:1 |
| dark |  | chart-7 | accent | surface | 5.11:1 | 3.00:1 |
| dark | contrast: more | chart-7 | accent | surface | 5.11:1 | 3.00:1 |
| light |  | success | contrast-muted | surface | 7.69:1 | 4.50:1 |
| dark |  | chart-4 | accent | surface | 5.13:1 | 3.00:1 |
| dark | contrast: more | chart-4 | accent | surface | 5.13:1 | 3.00:1 |
| light |  | chart-3 | contrast-muted | surface | 7.71:1 | 4.50:1 |
| dark |  | chart-2 | accent | surface | 5.22:1 | 3.00:1 |
| dark | contrast: more | chart-2 | accent | surface | 5.22:1 | 3.00:1 |
| dark |  | chart-6 | accent | surface | 5.24:1 | 3.00:1 |
| dark | contrast: more | chart-6 | accent | surface | 5.24:1 | 3.00:1 |
| light |  | chart-8 | contrast-muted | surface | 7.88:1 | 4.50:1 |
| dark |  | primary | accent | surface | 5.29:1 | 3.00:1 |
| dark | contrast: more | primary | accent | surface | 5.29:1 | 3.00:1 |
| light |  | chart-5 | contrast-muted | surface | 7.98:1 | 4.50:1 |
| dark |  | warning | accent | surface | 5.35:1 | 3.00:1 |
| dark | contrast: more | warning | accent | surface | 5.35:1 | 3.00:1 |
| light |  | info | contrast-muted | surface | 8.08:1 | 4.50:1 |
| dark |  | chart-1 | accent | surface | 5.45:1 | 3.00:1 |
| dark | contrast: more | chart-1 | accent | surface | 5.45:1 | 3.00:1 |
| dark |  | neutral | accent | surface | 5.47:1 | 3.00:1 |
| dark | contrast: more | neutral | accent | surface | 5.47:1 | 3.00:1 |
| light |  | neutral | contrast-muted | surface | 8.22:1 | 4.50:1 |
| dark |  | info | accent | surface | 5.51:1 | 3.00:1 |
| dark | contrast: more | info | accent | surface | 5.51:1 | 3.00:1 |
| light |  | chart-1 | contrast-muted | surface | 8.32:1 | 4.50:1 |
| light |  | warning | contrast-muted | surface | 8.35:1 | 4.50:1 |
| dark |  | chart-8 | accent | surface | 5.62:1 | 3.00:1 |
| dark | contrast: more | chart-8 | accent | surface | 5.62:1 | 3.00:1 |
| light |  | primary | contrast-muted | surface | 8.43:1 | 4.50:1 |
| dark |  | chart-5 | accent | surface | 5.65:1 | 3.00:1 |
| dark | contrast: more | chart-5 | accent | surface | 5.65:1 | 3.00:1 |
| light |  | chart-2 | contrast-muted | surface | 8.60:1 | 4.50:1 |
| dark |  | chart-3 | accent | surface | 5.75:1 | 3.00:1 |
| dark | contrast: more | chart-3 | accent | surface | 5.75:1 | 3.00:1 |
| dark |  | success | accent | surface | 5.76:1 | 3.00:1 |
| dark | contrast: more | success | accent | surface | 5.76:1 | 3.00:1 |
| light |  | chart-6 | contrast-muted | surface | 8.76:1 | 4.50:1 |
| light |  | danger | contrast | selected-hover | 8.77:1 | 4.50:1 |
| dark |  | danger | contrast-muted | surface | 8.87:1 | 4.50:1 |
| dark |  | chart-7 | contrast-muted | surface | 8.90:1 | 4.50:1 |
| light |  | chart-4 | contrast-muted | surface | 8.91:1 | 4.50:1 |
| light |  | chart-7 | contrast-muted | surface | 8.91:1 | 4.50:1 |
| light |  | chart-3 | contrast | selected-hover | 8.91:1 | 4.50:1 |
| light |  | chart-7 | contrast | selected-hover | 8.92:1 | 4.50:1 |
| dark |  | chart-4 | contrast-muted | surface | 8.92:1 | 4.50:1 |
| light |  | chart-8 | contrast | selected-hover | 8.94:1 | 4.50:1 |
| light |  | danger | contrast-muted | surface | 8.94:1 | 4.50:1 |
| light |  | chart-2 | contrast | selected-hover | 8.94:1 | 4.50:1 |
| light |  | primary | contrast | selected-hover | 8.95:1 | 4.50:1 |
| light |  | neutral | contrast | selected-hover | 8.95:1 | 4.50:1 |
| light |  | chart-4 | contrast | selected-hover | 8.96:1 | 4.50:1 |
| light |  | warning | contrast | selected-hover | 8.97:1 | 4.50:1 |
| light |  | info | contrast | selected-hover | 8.99:1 | 4.50:1 |
| light |  | success | contrast | selected-hover | 9.00:1 | 4.50:1 |
| light |  | chart-1 | contrast | selected-hover | 9.00:1 | 4.50:1 |
| light |  | chart-5 | contrast | selected-hover | 9.01:1 | 4.50:1 |
| light |  | chart-6 | contrast | selected-hover | 9.02:1 | 4.50:1 |
| dark |  | chart-2 | contrast-muted | surface | 9.04:1 | 4.50:1 |
| dark |  | chart-6 | contrast-muted | surface | 9.08:1 | 4.50:1 |
| dark |  | primary | contrast-muted | surface | 9.09:1 | 4.50:1 |
| dark |  | warning | contrast-muted | surface | 9.17:1 | 4.50:1 |
| dark |  | neutral | contrast-muted | surface | 9.27:1 | 4.50:1 |
| dark |  | chart-1 | contrast-muted | surface | 9.30:1 | 4.50:1 |
| dark |  | info | contrast-muted | surface | 9.34:1 | 4.50:1 |
| dark |  | chart-8 | contrast-muted | surface | 9.42:1 | 4.50:1 |
| dark |  | chart-5 | contrast-muted | surface | 9.48:1 | 4.50:1 |
| dark |  | chart-3 | contrast-muted | surface | 9.57:1 | 4.50:1 |
| dark |  | success | contrast-muted | surface | 9.57:1 | 4.50:1 |
| light |  | danger | contrast | selected | 9.77:1 | 4.50:1 |
| light |  | chart-3 | contrast | selected | 9.82:1 | 4.50:1 |
| light |  | chart-8 | contrast | selected | 9.86:1 | 4.50:1 |
| light |  | success | contrast | selected | 9.91:1 | 4.50:1 |
| light |  | neutral | contrast | selected | 9.92:1 | 4.50:1 |
| light |  | primary | contrast | selected | 9.93:1 | 4.50:1 |
| light |  | chart-7 | contrast | selected | 9.93:1 | 4.50:1 |
| light |  | chart-2 | contrast | selected | 9.93:1 | 4.50:1 |
| light |  | info | contrast | selected | 9.94:1 | 4.50:1 |
| light |  | warning | contrast | selected | 9.94:1 | 4.50:1 |
| light |  | chart-5 | contrast | selected | 9.95:1 | 4.50:1 |
| dark |  | chart-3 | contrast | selected-hover | 9.96:1 | 4.50:1 |
| dark |  | success | contrast | selected-hover | 9.96:1 | 4.50:1 |
| light |  | chart-1 | contrast | selected | 9.96:1 | 4.50:1 |
| light |  | chart-4 | contrast | selected | 9.97:1 | 4.50:1 |
| dark |  | chart-8 | contrast | selected-hover | 10.02:1 | 4.50:1 |
| light |  | chart-6 | contrast | selected | 10.02:1 | 4.50:1 |
| dark |  | chart-5 | contrast | selected-hover | 10.05:1 | 4.50:1 |
| dark |  | info | contrast | selected-hover | 10.12:1 | 4.50:1 |
| dark |  | neutral | contrast | selected-hover | 10.16:1 | 4.50:1 |
| dark |  | chart-1 | contrast | selected-hover | 10.17:1 | 4.50:1 |
| dark |  | warning | contrast | selected-hover | 10.22:1 | 4.50:1 |
| dark |  | primary | contrast | selected-hover | 10.26:1 | 4.50:1 |
| dark |  | chart-2 | contrast | selected-hover | 10.31:1 | 4.50:1 |
| dark |  | chart-6 | contrast | selected-hover | 10.32:1 | 4.50:1 |
| light | contrast: more | danger | contrast | selected-hover | 10.36:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | selected-hover | 10.37:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | selected-hover | 10.37:1 | 4.50:1 |
| dark |  | chart-4 | contrast | selected-hover | 10.39:1 | 4.50:1 |
| dark |  | chart-7 | contrast | selected-hover | 10.39:1 | 4.50:1 |
| dark |  | danger | contrast | selected-hover | 10.40:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | selected-hover | 10.48:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | selected-hover | 10.50:1 | 4.50:1 |
| light | contrast: more | primary | contrast | selected-hover | 10.57:1 | 4.50:1 |
| light | contrast: more | warning | contrast | selected-hover | 10.62:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | selected-hover | 10.65:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | selected-hover | 10.69:1 | 4.50:1 |
| light | contrast: more | info | contrast | selected-hover | 10.76:1 | 4.50:1 |
| light |  | chart-3 | contrast | active | 10.80:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | selected-hover | 10.84:1 | 4.50:1 |
| light |  | danger | contrast | active | 10.84:1 | 4.50:1 |
| light |  | chart-8 | contrast | active | 10.85:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | selected-hover | 10.88:1 | 4.50:1 |
| light |  | success | contrast | active | 10.90:1 | 4.50:1 |
| light | contrast: more | success | contrast | selected-hover | 10.94:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | selected-hover | 10.94:1 | 4.50:1 |
| light |  | neutral | contrast | active | 10.95:1 | 4.50:1 |
| light |  | info | contrast | active | 10.95:1 | 4.50:1 |
| light |  | chart-5 | contrast | active | 10.96:1 | 4.50:1 |
| light |  | primary | contrast | active | 10.98:1 | 4.50:1 |
| light |  | warning | contrast | active | 10.99:1 | 4.50:1 |
| light |  | chart-1 | contrast | active | 11.00:1 | 4.50:1 |
| light |  | chart-2 | contrast | active | 11.00:1 | 4.50:1 |
| light |  | chart-7 | contrast | active | 11.02:1 | 4.50:1 |
| light |  | chart-4 | contrast | active | 11.07:1 | 4.50:1 |
| light |  | chart-6 | contrast | active | 11.10:1 | 4.50:1 |
| dark | contrast: more | success | contrast | selected-hover | 11.13:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | selected-hover | 11.13:1 | 4.50:1 |
| dark |  | chart-3 | contrast | selected | 11.20:1 | 4.50:1 |
| dark |  | success | contrast | selected | 11.21:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | selected-hover | 11.22:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | selected-hover | 11.24:1 | 4.50:1 |
| dark |  | chart-8 | contrast | selected | 11.25:1 | 4.50:1 |
| dark |  | chart-5 | contrast | selected | 11.28:1 | 4.50:1 |
| dark |  | info | contrast | selected | 11.34:1 | 4.50:1 |
| dark | contrast: more | info | contrast | selected-hover | 11.36:1 | 4.50:1 |
| dark |  | neutral | contrast | selected | 11.37:1 | 4.50:1 |
| dark |  | chart-1 | contrast | selected | 11.38:1 | 4.50:1 |
| dark |  | warning | contrast | selected | 11.42:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | selected-hover | 11.42:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | selected-hover | 11.43:1 | 4.50:1 |
| dark |  | primary | contrast | selected | 11.45:1 | 4.50:1 |
| dark |  | chart-2 | contrast | selected | 11.50:1 | 4.50:1 |
| dark |  | chart-6 | contrast | selected | 11.50:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | selected-hover | 11.51:1 | 4.50:1 |
| light | contrast: more | danger | contrast | selected | 11.53:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | selected | 11.55:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | selected | 11.55:1 | 4.50:1 |
| dark |  | chart-4 | contrast | selected | 11.55:1 | 4.50:1 |
| dark |  | chart-7 | contrast | selected | 11.56:1 | 4.50:1 |
| dark |  | danger | contrast | selected | 11.56:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | selected-hover | 11.57:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | selected-hover | 11.65:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | selected | 11.65:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | selected-hover | 11.65:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | selected | 11.66:1 | 4.50:1 |
| light | contrast: more | primary | contrast | selected | 11.73:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | selected-hover | 11.76:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | selected-hover | 11.76:1 | 4.50:1 |
| light | contrast: more | warning | contrast | selected | 11.77:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | selected | 11.79:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | selected-hover | 11.80:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | selected | 11.83:1 | 4.50:1 |
| light |  | chart-3 | contrast | hover | 11.84:1 | 4.50:1 |
| light | contrast: more | info | contrast | selected | 11.89:1 | 4.50:1 |
| light |  | chart-8 | contrast | hover | 11.91:1 | 4.50:1 |
| light |  | success | contrast | hover | 11.95:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | selected | 11.97:1 | 4.50:1 |
| light |  | danger | contrast | hover | 12.00:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | selected | 12.00:1 | 4.50:1 |
| light |  | chart-5 | contrast | hover | 12.03:1 | 4.50:1 |
| light |  | info | contrast | hover | 12.05:1 | 4.50:1 |
| light | contrast: more | success | contrast | selected | 12.05:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | selected | 12.06:1 | 4.50:1 |
| light |  | neutral | contrast | hover | 12.06:1 | 4.50:1 |
| light |  | warning | contrast | hover | 12.11:1 | 4.50:1 |
| light |  | chart-1 | contrast | hover | 12.11:1 | 4.50:1 |
| light |  | primary | contrast | hover | 12.11:1 | 4.50:1 |
| light |  | chart-2 | contrast | hover | 12.15:1 | 4.50:1 |
| light |  | chart-7 | contrast | hover | 12.19:1 | 4.50:1 |
| light |  | chart-4 | contrast | hover | 12.25:1 | 4.50:1 |
| light |  | chart-6 | contrast | hover | 12.27:1 | 4.50:1 |
| dark |  | chart-3 | contrast | active | 12.47:1 | 4.50:1 |
| dark |  | success | contrast | active | 12.49:1 | 4.50:1 |
| dark |  | chart-8 | contrast | active | 12.52:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | selected | 12.52:1 | 4.50:1 |
| dark | contrast: more | success | contrast | selected | 12.52:1 | 4.50:1 |
| dark |  | chart-5 | contrast | active | 12.55:1 | 4.50:1 |
| dark |  | info | contrast | active | 12.59:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | selected | 12.60:1 | 4.50:1 |
| dark |  | neutral | contrast | active | 12.61:1 | 4.50:1 |
| dark |  | chart-1 | contrast | active | 12.62:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | selected | 12.63:1 | 4.50:1 |
| dark |  | warning | contrast | active | 12.64:1 | 4.50:1 |
| dark |  | primary | contrast | active | 12.66:1 | 4.50:1 |
| dark |  | chart-2 | contrast | active | 12.70:1 | 4.50:1 |
| dark |  | chart-6 | contrast | active | 12.70:1 | 4.50:1 |
| dark | contrast: more | info | contrast | selected | 12.72:1 | 4.50:1 |
| dark |  | chart-4 | contrast | active | 12.73:1 | 4.50:1 |
| dark |  | danger | contrast | active | 12.74:1 | 4.50:1 |
| dark |  | chart-7 | contrast | active | 12.74:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | selected | 12.79:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | selected | 12.79:1 | 4.50:1 |
| light | contrast: more | danger | contrast | active | 12.80:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | active | 12.81:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | active | 12.82:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | selected | 12.86:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | active | 12.91:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | selected | 12.91:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | active | 12.92:1 | 4.50:1 |
| light |  | chart-3 | contrast | muted | 12.95:1 | 4.50:1 |
| light | contrast: more | primary | contrast | active | 12.98:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | selected | 12.98:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | selected | 12.98:1 | 4.50:1 |
| light | contrast: more | warning | contrast | active | 13.01:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | active | 13.02:1 | 4.50:1 |
| light |  | chart-8 | contrast | muted | 13.04:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | active | 13.06:1 | 4.50:1 |
| light |  | success | contrast | muted | 13.06:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | selected | 13.08:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | selected | 13.09:1 | 4.50:1 |
| light | contrast: more | info | contrast | active | 13.11:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | selected | 13.12:1 | 4.50:1 |
| light |  | chart-5 | contrast | muted | 13.18:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | active | 13.18:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | active | 13.21:1 | 4.50:1 |
| light |  | info | contrast | muted | 13.21:1 | 4.50:1 |
| light | contrast: more | success | contrast | active | 13.24:1 | 4.50:1 |
| light |  | danger | contrast | muted | 13.24:1 | 4.50:1 |
| light |  | neutral | contrast | muted | 13.25:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | active | 13.25:1 | 4.50:1 |
| light |  | chart-1 | contrast | muted | 13.30:1 | 4.50:1 |
| light |  | warning | contrast | muted | 13.31:1 | 4.50:1 |
| light |  | primary | contrast | muted | 13.32:1 | 4.50:1 |
| light |  | chart-2 | contrast | muted | 13.37:1 | 4.50:1 |
| light |  | chart-7 | contrast | muted | 13.45:1 | 4.50:1 |
| light |  | chart-4 | contrast | muted | 13.51:1 | 4.50:1 |
| light |  | chart-6 | contrast | muted | 13.51:1 | 4.50:1 |
| dark | contrast: more | danger | contrast-muted | surface | 13.63:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast-muted | surface | 13.64:1 | 4.50:1 |
| light | contrast: more | success | contrast-muted | surface | 13.67:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast-muted | surface | 13.68:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast-muted | surface | 13.68:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast-muted | surface | 13.73:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast-muted | surface | 13.74:1 | 4.50:1 |
| dark |  | chart-3 | contrast | hover | 13.74:1 | 4.50:1 |
| dark |  | chart-8 | contrast | hover | 13.77:1 | 4.50:1 |
| dark |  | success | contrast | hover | 13.77:1 | 4.50:1 |
| dark | contrast: more | primary | contrast-muted | surface | 13.77:1 | 4.50:1 |
| dark |  | chart-5 | contrast | hover | 13.80:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast-muted | surface | 13.81:1 | 4.50:1 |
| dark |  | info | contrast | hover | 13.82:1 | 4.50:1 |
| dark | contrast: more | warning | contrast-muted | surface | 13.82:1 | 4.50:1 |
| dark |  | neutral | contrast | hover | 13.83:1 | 4.50:1 |
| dark |  | chart-1 | contrast | hover | 13.84:1 | 4.50:1 |
| dark |  | warning | contrast | hover | 13.84:1 | 4.50:1 |
| dark |  | primary | contrast | hover | 13.85:1 | 4.50:1 |
| dark |  | chart-2 | contrast | hover | 13.87:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast-muted | surface | 13.87:1 | 4.50:1 |
| dark |  | chart-6 | contrast | hover | 13.88:1 | 4.50:1 |
| dark |  | danger | contrast | hover | 13.88:1 | 4.50:1 |
| dark |  | chart-4 | contrast | hover | 13.88:1 | 4.50:1 |
| dark |  | chart-7 | contrast | hover | 13.89:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast-muted | surface | 13.90:1 | 4.50:1 |
| dark | contrast: more | info | contrast-muted | surface | 13.91:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast-muted | surface | 13.91:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast-muted | surface | 13.93:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | active | 13.95:1 | 4.50:1 |
| dark | contrast: more | success | contrast | active | 13.96:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast-muted | surface | 14.00:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | active | 14.02:1 | 4.50:1 |
| dark | contrast: more | success | contrast-muted | surface | 14.03:1 | 4.50:1 |
| light | contrast: more | info | contrast-muted | surface | 14.04:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | active | 14.05:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast-muted | surface | 14.06:1 | 4.50:1 |
| dark | contrast: more | info | contrast | active | 14.12:1 | 4.50:1 |
| light |  | chart-3 | contrast | subtle | 14.14:1 | 4.50:1 |
| light | contrast: more | danger | contrast | hover | 14.17:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | hover | 14.18:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | active | 14.18:1 | 4.50:1 |
| light | contrast: more | neutral | contrast-muted | surface | 14.18:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | active | 14.18:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | hover | 14.18:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | active | 14.23:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast-muted | surface | 14.24:1 | 4.50:1 |
| light |  | chart-8 | contrast | subtle | 14.25:1 | 4.50:1 |
| light |  | success | contrast | subtle | 14.26:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | hover | 14.26:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | hover | 14.27:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | active | 14.28:1 | 4.50:1 |
| light | contrast: more | warning | contrast-muted | surface | 14.29:1 | 4.50:1 |
| light | contrast: more | primary | contrast | hover | 14.31:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | active | 14.34:1 | 4.50:1 |
| light | contrast: more | warning | contrast | hover | 14.34:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | active | 14.34:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | hover | 14.34:1 | 4.50:1 |
| light | contrast: more | primary | contrast-muted | surface | 14.37:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | hover | 14.38:1 | 4.50:1 |
| light |  | chart-5 | contrast | subtle | 14.40:1 | 4.50:1 |
| light | contrast: more | info | contrast | hover | 14.42:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | active | 14.42:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | active | 14.42:1 | 4.50:1 |
| light |  | info | contrast | subtle | 14.45:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | active | 14.45:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | hover | 14.47:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | hover | 14.50:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast-muted | surface | 14.51:1 | 4.50:1 |
| light | contrast: more | success | contrast | hover | 14.52:1 | 4.50:1 |
| light |  | neutral | contrast | subtle | 14.52:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | hover | 14.53:1 | 4.50:1 |
| light |  | chart-1 | contrast | subtle | 14.56:1 | 4.50:1 |
| light |  | danger | contrast | subtle | 14.57:1 | 4.50:1 |
| light | contrast: more | danger | contrast-muted | surface | 14.57:1 | 4.50:1 |
| light |  | warning | contrast | subtle | 14.58:1 | 4.50:1 |
| light |  | primary | contrast | subtle | 14.61:1 | 4.50:1 |
| light |  | chart-2 | contrast | subtle | 14.68:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast-muted | surface | 14.72:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast-muted | surface | 14.78:1 | 4.50:1 |
| light |  | chart-7 | contrast | subtle | 14.79:1 | 4.50:1 |
| light |  | chart-6 | contrast | subtle | 14.85:1 | 4.50:1 |
| light |  | chart-4 | contrast | subtle | 14.87:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast-muted | surface | 14.87:1 | 4.50:1 |
| dark |  | danger | contrast | muted | 14.93:1 | 4.50:1 |
| dark |  | chart-3 | contrast | muted | 14.94:1 | 4.50:1 |
| dark |  | chart-8 | contrast | muted | 14.94:1 | 4.50:1 |
| dark |  | chart-4 | contrast | muted | 14.95:1 | 4.50:1 |
| dark |  | primary | contrast | muted | 14.95:1 | 4.50:1 |
| dark |  | chart-7 | contrast | muted | 14.95:1 | 4.50:1 |
| dark |  | warning | contrast | muted | 14.96:1 | 4.50:1 |
| dark |  | chart-2 | contrast | muted | 14.96:1 | 4.50:1 |
| dark |  | neutral | contrast | muted | 14.96:1 | 4.50:1 |
| dark |  | success | contrast | muted | 14.96:1 | 4.50:1 |
| dark |  | info | contrast | muted | 14.97:1 | 4.50:1 |
| light |  | chart-3 | contrast | zebra | 14.97:1 | 4.50:1 |
| dark |  | chart-6 | contrast | muted | 14.97:1 | 4.50:1 |
| dark |  | chart-1 | contrast | muted | 14.97:1 | 4.50:1 |
| dark |  | chart-5 | contrast | muted | 14.97:1 | 4.50:1 |
| light |  | chart-8 | contrast | zebra | 15.09:1 | 4.50:1 |
| light |  | success | contrast | zebra | 15.09:1 | 4.50:1 |
| light |  | chart-5 | contrast | zebra | 15.25:1 | 4.50:1 |
| light |  | info | contrast | zebra | 15.32:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | hover | 15.36:1 | 4.50:1 |
| dark | contrast: more | success | contrast | hover | 15.38:1 | 4.50:1 |
| light |  | neutral | contrast | zebra | 15.41:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | hover | 15.42:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | hover | 15.45:1 | 4.50:1 |
| light |  | chart-1 | contrast | zebra | 15.45:1 | 4.50:1 |
| light |  | warning | contrast | zebra | 15.48:1 | 4.50:1 |
| dark | contrast: more | info | contrast | hover | 15.50:1 | 4.50:1 |
| light |  | danger | contrast | zebra | 15.50:1 | 4.50:1 |
| light |  | primary | contrast | zebra | 15.52:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | hover | 15.54:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | hover | 15.55:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | hover | 15.58:1 | 4.50:1 |
| light |  | chart-2 | contrast | zebra | 15.61:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | hover | 15.62:1 | 4.50:1 |
| light | contrast: more | danger | contrast | muted | 15.64:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | muted | 15.64:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | muted | 15.65:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | hover | 15.66:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | hover | 15.66:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | muted | 15.71:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | muted | 15.71:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | hover | 15.72:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | hover | 15.72:1 | 4.50:1 |
| light | contrast: more | primary | contrast | muted | 15.74:1 | 4.50:1 |
| light |  | chart-7 | contrast | zebra | 15.74:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | hover | 15.75:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | muted | 15.76:1 | 4.50:1 |
| light | contrast: more | warning | contrast | muted | 15.76:1 | 4.50:1 |
| light |  | chart-6 | contrast | zebra | 15.78:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | muted | 15.79:1 | 4.50:1 |
| light | contrast: more | info | contrast | muted | 15.81:1 | 4.50:1 |
| light |  | chart-4 | contrast | zebra | 15.82:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | muted | 15.85:1 | 4.50:1 |
| dark |  | danger | contrast | subtle | 15.86:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | muted | 15.87:1 | 4.50:1 |
| light | contrast: more | success | contrast | muted | 15.88:1 | 4.50:1 |
| dark |  | chart-4 | contrast | subtle | 15.88:1 | 4.50:1 |
| dark |  | chart-7 | contrast | subtle | 15.89:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | muted | 15.90:1 | 4.50:1 |
| dark |  | chart-2 | contrast | subtle | 15.91:1 | 4.50:1 |
| dark |  | chart-6 | contrast | subtle | 15.92:1 | 4.50:1 |
| dark |  | primary | contrast | subtle | 15.92:1 | 4.50:1 |
| dark |  | warning | contrast | subtle | 15.94:1 | 4.50:1 |
| dark |  | neutral | contrast | subtle | 15.96:1 | 4.50:1 |
| dark |  | chart-1 | contrast | subtle | 15.97:1 | 4.50:1 |
| dark |  | info | contrast | subtle | 15.98:1 | 4.50:1 |
| dark |  | chart-8 | contrast | subtle | 15.98:1 | 4.50:1 |
| dark |  | chart-3 | contrast | subtle | 15.99:1 | 4.50:1 |
| dark |  | chart-5 | contrast | subtle | 16.01:1 | 4.50:1 |
| dark |  | success | contrast | subtle | 16.02:1 | 4.50:1 |
| light |  | chart-3 | contrast | surface | 16.30:1 | 4.50:1 |
| dark |  | danger | contrast | zebra | 16.38:1 | 4.50:1 |
| dark |  | chart-4 | contrast | zebra | 16.41:1 | 4.50:1 |
| dark |  | chart-7 | contrast | zebra | 16.42:1 | 4.50:1 |
| light |  | success | contrast | surface | 16.44:1 | 4.50:1 |
| light |  | chart-8 | contrast | surface | 16.44:1 | 4.50:1 |
| dark |  | chart-2 | contrast | zebra | 16.46:1 | 4.50:1 |
| dark |  | chart-6 | contrast | zebra | 16.47:1 | 4.50:1 |
| dark |  | primary | contrast | zebra | 16.48:1 | 4.50:1 |
| dark |  | warning | contrast | zebra | 16.50:1 | 4.50:1 |
| dark |  | neutral | contrast | zebra | 16.52:1 | 4.50:1 |
| dark |  | chart-1 | contrast | zebra | 16.54:1 | 4.50:1 |
| dark |  | info | contrast | zebra | 16.55:1 | 4.50:1 |
| dark |  | chart-8 | contrast | zebra | 16.57:1 | 4.50:1 |
| dark |  | chart-5 | contrast | zebra | 16.60:1 | 4.50:1 |
| dark |  | chart-3 | contrast | zebra | 16.60:1 | 4.50:1 |
| dark |  | success | contrast | zebra | 16.62:1 | 4.50:1 |
| light |  | chart-5 | contrast | surface | 16.62:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | muted | 16.70:1 | 4.50:1 |
| light |  | info | contrast | surface | 16.71:1 | 4.50:1 |
| dark | contrast: more | success | contrast | muted | 16.72:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | muted | 16.73:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | muted | 16.76:1 | 4.50:1 |
| dark | contrast: more | info | contrast | muted | 16.79:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | muted | 16.82:1 | 4.50:1 |
| light |  | neutral | contrast | surface | 16.82:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | muted | 16.82:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | muted | 16.84:1 | 4.50:1 |
| light |  | chart-1 | contrast | surface | 16.86:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | muted | 16.86:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | muted | 16.89:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | muted | 16.89:1 | 4.50:1 |
| light |  | warning | contrast | surface | 16.90:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | muted | 16.93:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | muted | 16.93:1 | 4.50:1 |
| light |  | primary | contrast | surface | 16.94:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | muted | 16.95:1 | 4.50:1 |
| light |  | danger | contrast | surface | 16.95:1 | 4.50:1 |
| light |  | chart-2 | contrast | surface | 17.05:1 | 4.50:1 |
| dark |  | danger | contrast | surface | 17.14:1 | 4.50:1 |
| dark |  | chart-7 | contrast | surface | 17.15:1 | 4.50:1 |
| dark |  | chart-8 | contrast | surface | 17.15:1 | 4.50:1 |
| dark |  | primary | contrast | surface | 17.18:1 | 4.50:1 |
| dark |  | chart-2 | contrast | surface | 17.19:1 | 4.50:1 |
| dark |  | chart-4 | contrast | surface | 17.19:1 | 4.50:1 |
| dark |  | warning | contrast | surface | 17.20:1 | 4.50:1 |
| dark |  | success | contrast | surface | 17.20:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | subtle | 17.20:1 | 4.50:1 |
| dark |  | info | contrast | surface | 17.20:1 | 4.50:1 |
| dark |  | neutral | contrast | surface | 17.20:1 | 4.50:1 |
| light | contrast: more | danger | contrast | subtle | 17.20:1 | 4.50:1 |
| light |  | chart-7 | contrast | surface | 17.21:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | subtle | 17.21:1 | 4.50:1 |
| dark |  | chart-5 | contrast | surface | 17.23:1 | 4.50:1 |
| dark |  | chart-1 | contrast | surface | 17.24:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | subtle | 17.25:1 | 4.50:1 |
| light |  | chart-6 | contrast | surface | 17.25:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | subtle | 17.26:1 | 4.50:1 |
| dark |  | chart-3 | contrast | surface | 17.26:1 | 4.50:1 |
| light | contrast: more | primary | contrast | subtle | 17.26:1 | 4.50:1 |
| dark |  | chart-6 | contrast | surface | 17.26:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | subtle | 17.27:1 | 4.50:1 |
| light | contrast: more | warning | contrast | subtle | 17.27:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | subtle | 17.29:1 | 4.50:1 |
| light |  | chart-4 | contrast | surface | 17.30:1 | 4.50:1 |
| light | contrast: more | info | contrast | subtle | 17.30:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | subtle | 17.32:1 | 4.50:1 |
| light | contrast: more | success | contrast | subtle | 17.32:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | subtle | 17.34:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | subtle | 17.35:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | subtle | 17.88:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | subtle | 17.90:1 | 4.50:1 |
| dark | contrast: more | success | contrast | subtle | 17.90:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | subtle | 17.92:1 | 4.50:1 |
| dark | contrast: more | info | contrast | subtle | 17.93:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | subtle | 17.94:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | subtle | 17.94:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | subtle | 17.95:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | subtle | 17.96:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | subtle | 17.97:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | subtle | 17.97:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | subtle | 17.99:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | subtle | 17.99:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | subtle | 18.00:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | zebra | 18.30:1 | 4.50:1 |
| light | contrast: more | danger | contrast | zebra | 18.31:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | zebra | 18.32:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | zebra | 18.33:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | zebra | 18.33:1 | 4.50:1 |
| light | contrast: more | primary | contrast | zebra | 18.33:1 | 4.50:1 |
| light | contrast: more | warning | contrast | zebra | 18.34:1 | 4.50:1 |
| light | contrast: more | info | contrast | zebra | 18.34:1 | 4.50:1 |
| light | contrast: more | success | contrast | zebra | 18.34:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | zebra | 18.35:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | zebra | 18.35:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | zebra | 18.35:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | zebra | 18.37:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | zebra | 18.37:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | zebra | 18.56:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | zebra | 18.56:1 | 4.50:1 |
| dark | contrast: more | success | contrast | zebra | 18.57:1 | 4.50:1 |
| dark | contrast: more | info | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | zebra | 18.58:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | zebra | 18.59:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | zebra | 18.59:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | zebra | 18.59:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | zebra | 18.59:1 | 4.50:1 |
| dark | contrast: more | chart-8 | contrast | surface | 19.21:1 | 4.50:1 |
| dark | contrast: more | success | contrast | surface | 19.21:1 | 4.50:1 |
| dark | contrast: more | chart-5 | contrast | surface | 19.29:1 | 4.50:1 |
| dark | contrast: more | chart-3 | contrast | surface | 19.29:1 | 4.50:1 |
| dark | contrast: more | info | contrast | surface | 19.30:1 | 4.50:1 |
| dark | contrast: more | neutral | contrast | surface | 19.34:1 | 4.50:1 |
| dark | contrast: more | warning | contrast | surface | 19.36:1 | 4.50:1 |
| dark | contrast: more | chart-1 | contrast | surface | 19.37:1 | 4.50:1 |
| dark | contrast: more | primary | contrast | surface | 19.38:1 | 4.50:1 |
| dark | contrast: more | chart-2 | contrast | surface | 19.41:1 | 4.50:1 |
| dark | contrast: more | chart-7 | contrast | surface | 19.41:1 | 4.50:1 |
| dark | contrast: more | danger | contrast | surface | 19.44:1 | 4.50:1 |
| dark | contrast: more | chart-4 | contrast | surface | 19.47:1 | 4.50:1 |
| dark | contrast: more | chart-6 | contrast | surface | 19.49:1 | 4.50:1 |
| light | contrast: more | success | contrast | surface | 19.97:1 | 4.50:1 |
| light | contrast: more | info | contrast | surface | 20.00:1 | 4.50:1 |
| light | contrast: more | chart-5 | contrast | surface | 20.00:1 | 4.50:1 |
| light | contrast: more | chart-3 | contrast | surface | 20.00:1 | 4.50:1 |
| light | contrast: more | neutral | contrast | surface | 20.01:1 | 4.50:1 |
| light | contrast: more | chart-7 | contrast | surface | 20.01:1 | 4.50:1 |
| light | contrast: more | chart-8 | contrast | surface | 20.01:1 | 4.50:1 |
| light | contrast: more | warning | contrast | surface | 20.01:1 | 4.50:1 |
| light | contrast: more | primary | contrast | surface | 20.01:1 | 4.50:1 |
| light | contrast: more | chart-1 | contrast | surface | 20.02:1 | 4.50:1 |
| light | contrast: more | danger | contrast | surface | 20.02:1 | 4.50:1 |
| light | contrast: more | chart-2 | contrast | surface | 20.02:1 | 4.50:1 |
| light | contrast: more | chart-4 | contrast | surface | 20.03:1 | 4.50:1 |
| light | contrast: more | chart-6 | contrast | surface | 20.05:1 | 4.50:1 |
