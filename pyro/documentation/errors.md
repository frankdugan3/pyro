# DSL errors

Every Pyro DSL error has a stable code. Tools, tests and these docs use it.
`mix pyro.gen --diagnostics json` and the MCP `validate` tool return it in
the `code` field.

| Code | Meaning |
| --- | --- |
| `css_concept_property` | A `style` sets a CSS property that a concept on the same part owns. |
| `css_custom_property_value` | A custom property has no fallback and no value in every theme. |
| `css_forbidden_at_rule` | A `style` uses an at-rule that the emitters own. |
| `css_forbidden_selector` | A `style` selector uses a type, class or ID selector into the template. |
| `css_function_arguments` | A design function gets the wrong number or type of arguments. |
| `css_important` | A `style` declaration uses `!important`. |
| `css_propagation` | A `style` sets an inherited property on a part with a slot or nested component. |
| `css_public_write` | A `style` writes a public custom property directly. |
| `css_syntax` | The `~CSS` content has a syntax error. |
| `css_undeclared_private` | A `style` reads a private `--_` property that the component does not declare. |
| `css_unknown_custom_property` | A `--default()` call names a custom property that the component does not declare. |
| `css_unknown_function` | A dashed function is not a design accessor or a design function. |
| `css_unknown_part` | A `style` selector refers to a part that the template does not declare. |
| `css_unknown_property` | A `style` sets a CSS property that Pyro does not know. |
| `css_unknown_slot` | A `::slotted` selector refers to a slot that the template does not declare. |
| `css_unknown_state` | A `style` selector refers to a state that the component does not declare. |
| `css_unknown_token` | A design accessor refers to a token that the design does not define. |
| `css_unknown_variant` | A `style` selector refers to a variant value that the component does not declare. |
| `css_unreflected_prop` | A `style` selector refers to a prop that does not reflect to an attribute. |
| `css_unused_custom_property` | A declared custom property is never read with `--default()`. |
| `design_contrast` | A text and fill pair does not meet the WCAG 2.2 AA contrast ratio. |
| `design_default_theme` | The design does not have exactly one default theme. |
| `design_invalid` | The design file cannot be read, or does not have the expected shape. |
| `design_invalid_color` | A color value cannot be converted to OKLCH. |
| `design_separation` | Two ladder steps that appear together are too close in lightness. |
| `design_theme_property` | A theme sets a component custom property that is not themeable. |
| `design_unknown_role` | A design entity refers to a role that the design does not define. |
| `design_unknown_step` | A design entity refers to a ladder step that the design does not define. |
| `duplicate_message` | Two messages of a component have the same text, which would be one PO entry and one translation. |
| `duplicate_part` | Two elements declare the same part name. |
| `duplicate_slot` | Two outlets declare the same slot name. |
| `invalid_active_descendant` | An `active_descendant` names a list, a `control`, `options` or a `filter` that is not a part, repeats a list, or a `choose` event that the component does not declare with `id: :string`. |
| `invalid_announce` | An `announce` names a part that is not an element of the template, repeats a part, or names one that sets `role`, `aria-live` or `aria-atomic` itself. |
| `invalid_collection` | A `collection` is keyed by a field that is not a string, id or integer of its shape, a `:for` over it is not keyed by its key, or one that is not `whole` renders in more than one `:for`, inside another `:for`, as something other than an element without an `id`, in a parent without a `:part` or with other children, or is read outside its `:for`. |
| `invalid_controller` | A component declares more than one `controller`, or its `props:` names a prop that the component does not declare. |
| `invalid_declaration` | A `list_value`, `navigation`, `lanes`, `range` or `measure` names a prop, a slot, a field, an event or a collection that the component does not declare, or repeats; or a `range`'s `presence` misses `move`, `moving`, `pick_up` or `put_down`, or names something that is not a boolean prop, a prop of the right type or an event with the right detail in the controller's `emits:`. |
| `invalid_describe` | A `describe` names a part that is not an element of the template, is by a part that more than one element has or that is always hidden, or sets an attribute that the part sets itself. |
| `invalid_disclosure` | A `disclosure` is `on` a part that is not a `<details>`, repeats a part, names an `open:` that is not a boolean prop, or a `toggle:` event that the component does not declare with `detail: [open: :boolean]`. |
| `invalid_event` | A `native` event is on a component whose root is not one native element, or an `on:` names a part that the template does not declare. |
| `invalid_expectation` | An expectation names a part, attribute or component that does not exist, or has an unknown check. |
| `invalid_family` | A `family` is not the root of a family, a `context?` prop has no `context` entry of its family, or a `context` entry reads state. |
| `invalid_field` | A `field` repeats, names a frame that is not a field frame, a part that is not one element outside a `:for`, a part that sets an attribute the field sets, or a component without a `label` string or an `errors` list of strings. |
| `invalid_form_field` | A `form_field` names an unknown key, a prop that does not exist, is required or has the wrong type, or the component reads no id. |
| `invalid_fragment` | A fragment's arg has a type that Pyro does not know, or the name of a prop, a slot, a state or `id`. |
| `invalid_function` | A component's `functions:` (or its app's, libraries' or template extensions') lists a module that is not an Expr function (`Pyro.Expr.Function`), or two functions in scope have one name (or one TypeScript name), or one has the name of a built-in. |
| `invalid_guard` | A `read_only` names a prop that is not a boolean, or the template has no checkbox, radio or select for it, one without a `:part`, or one that binds the event it guards; or a `picker` names a part that is not a `<button>` beside an `<input>`, or one that binds `click`. |
| `invalid_helper` | A `helper` repeats a name or has the name of a function, has arguments or types that a helper cannot take, examples that do not fit (or any, when private), or a body that is not one expression of Expr or of another type than it declares. |
| `invalid_keep_focus` | A `keep_focus` names a list or a `fallback` that is not a part, or repeats a list. |
| `invalid_locales` | A library's `locales` or `default_locale` is not a CLDR locale, or the default is not in `locales`. |
| `invalid_message` | A `message` is not valid MessageFormat 2, uses a form that Pyro does not compile, or repeats a key. |
| `invalid_modal` | A `modal` names a part that is not a `<dialog>`, an `open:` that is not a boolean prop, or a `dismiss:` event without a `reason` that takes "escape" and "outside". |
| `invalid_motion` | A `motion` misses `items` (or its `flash` misses `moved`), names something that is not a part or a prop of the right type, a `lift` that is not `:tilt`, `:raise` or `:none`, a duration, an easing or a color role that the design does not define, repeats a name or the items of another motion, or runs in a controller that does not call it. |
| `invalid_popover` | A `popover` is `on` a part without the `popover` attribute, repeats a part, names an `open:` that is not a boolean prop, a `dismiss:` event that the component does not declare without a detail, or a `trigger:` that is not a part. |
| `invalid_reorder` | A `reorder` (or its `presence`) misses `items`, `handle` or `emit`, names a `move` in its `presence` (its items move by `emit`) or something that is not a part, a boolean prop, a prop of the right type or an event with the right detail in the controller's `emits:`, repeats a name, or runs in a controller that does not call it; or it is the keyword form of before. |
| `invalid_route` | A component's `route` does not start with `/`, has a param that is not a snake_case name, or declares a prop of a param that is not a string. |
| `invalid_roving` | A `roving` is the keyword form of before, repeats a name, names a part that does not exist, a `layout` that Pyro does not know, an option that its layout does not take, or an `activate`, `past_edge` or `expand` event that the component does not declare with the detail it sends. |
| `invalid_scroll_range` | A `scroll_range` names an event that the component does not declare with `start` and `end`, or is `on` a part that is not in the template or does not set `data-start` and `data-px`. |
| `invalid_zoned` | A `zoned` directive is not on a `datetime-local` input, names a prop that does not exist or is not a string, or sets an unknown option. |
| `invalid_zoom_keys` | A `zoom_keys` names a prop that is not an enum, an event that the component does not declare with the prop's enum in its detail, or an item that is not a part, or repeats a prop. |
| `library_duplicate_tag` | Two components in a library have the same tag name. |
| `library_unknown_component` | A library lists a module that is not a Pyro component. |
| `loop_id` | A nested component inside a `:for` has an `id` that does not read the loop variable, so every item renders the same `id`. |
| `missing_documentation` | A documented entity has no `description` or `guide`. |
| `missing_template` | A component has no `template`. |
| `prop_type` | A prop has a type that Pyro does not know, or a default that does not fit it. |
| `reserved_prop_name` | A prop uses a name that every framework output reserves (`class`, `style`, `children`, `ref`). |
| `slot_name_clash` | A slot has the name of a prop, so a framework component would have two props with one name. |
| `template_root` | The template does not have exactly one root element, or the root has a `:part`. |
| `template_syntax` | The `~PYRO` template has a syntax error. |
| `template_target` | A directive of a template extension is in a template emitted for a target that the extension does not lower. |
| `template_type` | An expression of the template has the wrong type, reads a name that is not a prop, or uses a form outside Expr. |
| `unknown_concept` | A template uses a concept, or a concept variant, intent or size, that the design does not define. |
| `unknown_event` | An `emit` refers to an event that the component does not declare. |
| `unknown_focus_part` | `focus_part` names a part that the template does not declare. |
| `unknown_icon` | A story or a nested component sets an icon prop to a name that the design's `icons` section does not define. |
| `unknown_message` | A `msg/2` reads a message that the component's `messages` section does not declare. |
| `unknown_reference` | An expression refers to a name that is not a prop, a state entry or a loop variable. |
| `unknown_state` | An action refers to a state entry that the component does not declare. |
| `unknown_story_frame` | A story's `frame` is not one of the elements that Studio renders around a component (`"ul"`, `"ol"`, `"menu"`). |
| `unknown_story_value` | A story or a behavior's `set_props` sets a prop or slot that the component does not declare. |
| `unused_fragment` | A fragment is not rendered by the template. |
| `unused_slot` | A declared slot is not rendered by the template. |
