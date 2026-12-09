# Rules for working with PyroManiac

PyroManiac makes Ash Framework resources ready for a UI: the surface of a
resource (`expose`), realtime, kanban boards, user-defined orders, saved
filters, bulk actions over RPC, and the navigation. Rendering belongs to a
separate renderer library; this package is render-agnostic by design.

The view DSL (`use PyroManiac`, `view`, `page`, `search`) is gone: pages
are `~PYRO` app components whose templates use the `:pm-` directives of
`PyroManiac.Template.Ash` (refer to [templates](usage-rules/templates.md)).

Read the relevant sub-rule under `usage-rules/` _before_ writing PyroManiac
code.

## Non-negotiable rules

- **Do not** import or reference renderer or web framework modules from
  PyroManiac extension code.
- Spark DSL entity keyword options **cannot** be passed inline when a `do`
  block is present. Use the entity macro inside the block.
- DSL validations belong in **transformers**, not verifiers. Validation
  tests use `assert_raise` + inline `defmodule`, which only catches errors
  raised during transformer phase.
- Every action interface is authorized with the scope of the user. No
  exceptions: never `authorize?: false` in UI code. What a UI shows comes
  from `Ash.can?(subject, scope, maybe_is: true, run_queries?: false)` on
  the server, or from AshTypescript on a client. Write policies whose
  strict check decides (simple checks of the actor first), so the answers
  are exact. Refer to `documentation/tutorials/policies.md`.
- The **surface** is required: a UI can use only the actions and fields
  that its resources `expose`. Do not add fields that no UI uses. Refer to
  [resource](usage-rules/resource.md).

## Sub-rules

| Topic                                   | When to read                                                                 |
| --------------------------------------- | ---------------------------------------------------------------------------- |
| [resource](usage-rules/resource.md)     | Adding `PyroManiac.Resource` to an Ash resource                              |
| [navigation](usage-rules/navigation.md) | Declaring a `PyroManiac.Navigation` module, and the command palette          |
| [kan_ban](usage-rules/kan_ban.md)       | Adding `PyroManiac.KanBan` to a resource for kanban support: static or dynamic lanes, and `PyroManiac.KanBan.Lanes` for a lane resource |
| [ordering](usage-rules/ordering.md)     | Adding `PyroManiac.Ordering` to a resource for a user-defined order          |
| [filter_presets](usage-rules/filter_presets.md) | Adding `PyroManiac.FilterPresets` to the resource that stores saved filters |
| [templates](usage-rules/templates.md)   | Writing a page: the `:pm-` directives in a `~PYRO` template                  |

## Generating code

Always prefer generators over hand-written boilerplate:

1. Run `mix help` (or `list_generators` in Tidewave) to find available tasks.
2. Pass `--yes` to non-interactive generator runs.
3. Use the generator output as a starting point and modify from there.

