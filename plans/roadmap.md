# Roadmap

Work deferred until after `plans/pyro.md` is done. Nothing here is
scheduled; the order is decided when that plan is finished.

## pyro_maniac

Each feature is authorized as every action interface is: with the scope
of the user, no exceptions.

**Kanban and ordering on more data layers.** `PyroManiac.KanBan` and
`PyroManiac.Ordering` rank with a fractional index (a `:string` rank) and
move with one atomic update. Only AshPostgres is supported: the
`pyro_fractional_key_between` PL/pgSQL function
(`PyroManiac.KanBan.PostgresExtension`), `MoveCard` in one statement, and an
index on the lane and the rank (`COLLATE "C"`).

| Data layer | Status | Work |
| --- | --- | --- |
| ETS | partial | the rank runs in Elixir (`FractionalKeyBetween`); `MoveCard` and the index are Postgres-only: a move in Elixir (read the neighbours, compute, update), no index |
| Mnesia | planned | as ETS, with the move in a Mnesia transaction |
| AshSQLite | planned | the rank as a SQLite expression (or in Elixir), the move in one statement or a transaction, an index with `BINARY` collation |
| AshCSV | planned | the rank in Elixir, the move as a read and an update of the file (no concurrent writers), no index |

For each: `FractionalKeyBetween` for the layer, `MoveCard` without a lost
update (one statement, else a transaction, else documented limits), the
setup transformer's index where the layer has indexes, and the KanBan
tests on the layer. Dynamic lanes and `PyroManiac.KanBan.Lanes` follow the
same table. Ordering also wants other algorithms than
`:fractional_index` (integer positions with renumbering, for small lists
read by position).

**Lists.** A map from a location field.

**Search.** Cross-resource search in the command palette (each resource
declares its search fields; Postgres `tsvector` where available, else
`ilike`), opening the record's view.

**Dashboards edited at run time.** Users arrange what a dashboard's
template offers: a `Dashboard` component whose children are tiles, which
users reorder, resize, hide and configure (filters, period). The layout
is stored per user (shareable) in a resource that pyro_maniac's extension
sets up, as `PyroManiac.FilterPresets` stores saved filters, and shared
through Ash policies. A stored layout that a code change breaks falls
back to the code's, with a message. Every read, action and policy stays
checked at compile time; users never write markup.

**History and undo.** A history behaviour that the app names (the
versions of a record: values, actor, time, action), with integrations for
AshPaperTrail, Ash temporal actions and AshEvents; restore a version
through an Ash action; a history (a timeline and a diff). Optimistic UI is
Ash's, not PyroManiac's.

**Navigation.** Count badges on navigation items (an aggregate of a read
action with a filter and a decoration, read with the user's scope,
updated by the resource's realtime topics); breadcrumbs from the
navigation tree and the chain of open records (an option turns them off);
a tenant switcher (the tenant resource, its read action and label field;
the renderer sets the Ash tenant of the scope).

**Row errors while typing.** A form with `:inputs` rows (New shipment's
lines) shows a row's errors only after submit. Check the rows while the
user types, as the action will run them (for example AshPhoenix's
`validate` with `errors(for_path: :all)` in a generated action, called
debounced), and put the errors on the rows.

## Pyro

**Rich text as a design concept.** `:concept={rich_text()}` is Pyro's own
concept with fixed rules (block spacing, list indent, links, code, quotes,
headings from tokens). Make it a concept of the design (the DTCG design
and Studio's design editor), so a design sets these values and Studio
shows them; it needs a concept shape without variants, intents or sizes.
