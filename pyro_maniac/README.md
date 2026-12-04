[![hex.pm](https://img.shields.io/hexpm/l/pyro_maniac.svg)](https://hex.pm/packages/pyro_maniac)
[![hex.pm](https://img.shields.io/hexpm/v/pyro_maniac.svg)](https://hex.pm/packages/pyro_maniac)
[![Documentation](https://img.shields.io/badge/documentation-gray)](https://hexdocs.pm/pyro_maniac)
[![hex.pm](https://img.shields.io/hexpm/dt/pyro_maniac.svg)](https://hex.pm/packages/pyro_maniac)
[![github.com](https://img.shields.io/github/last-commit/frankdugan3/pyro_maniac.svg)](https://github.com/frankdugan3/pyro_maniac)

# PyroManiac

Extensible, declarative, framework-agnostic UI for Ash Framework resources.

PyroManiac prepares Ash resources for a UI; rendering is provided by a
separate renderer library. The view DSL is gone: the pages of an app
become `~PYRO` app components, with Ash in the template language (in
progress).

- Compile-time validation (Spark transformers and verifiers)
- The surface of a resource (`expose`): the actions and the fields that a UI can use, with AshTypescript RPC actions (`PyroManiac.Domain.Typescript`)
- Realtime notifications (`realtime`) and presence topics
- Filters: one encoding of the state of a list (`PyroManiac.ListState`), chips, and filters that users save and share (`PyroManiac.FilterPresets`)
- Bulk actions on a selection or on every matching record (`PyroManiac.Bulk`, over RPC with `PyroManiac.Bulk.Rpc`)
- Declarative navigation (`PyroManiac.Navigation`) with a precomputed route manifest (checked for overlap) and a command palette
- Kanban support (`PyroManiac.KanBan`) with static lanes (an enum) or dynamic lanes (a `belongs_to`; lanes that users add, rename, delete, and move, stored with `PyroManiac.KanBan.Lanes`), and user-defined order (`PyroManiac.Ordering`) extensions on resources
- Configurable decorations: the meaning of a value, mapped to styles by each renderer
- Renderer-agnostic — pair with the renderer for your stack

## About

For more details on PyroManiac, check out the [About](https://hexdocs.pm/pyro_maniac/about.html) page.

## Installation

Follow the [Get Started](https://hexdocs.pm/pyro_maniac/get-started.html) guide
to add PyroManiac to your Ash project, then install the renderer library for your
chosen stack.

### Compile with `--warnings-as-errors`

An app that uses PyroManiac must compile with `--warnings-as-errors` (in CI,
and in its `precommit` alias):

```sh
mix compile --warnings-as-errors
```

Four checks are Spark verifiers (`ValidateDefaultLabel`, `VerifyExpose`,
`VerifyRealtime`, `VerifyRpc`). They run after the module compiles, so they
read other modules without adding compile-time dependencies, and their
errors are compiler warnings. Without the flag, an invalid surface or a
missing rpc action compiles and fails at run time.

## Development

As long as Elixir is already installed:

```sh
git clone git@github.com:frankdugan3/pyro_maniac.git
cd pyro_maniac
mix setup
```

For writing docs, there is a handy watcher script that automatically rebuilds/reloads the docs locally: `./watch_docs.sh`

## Prior Art

- [AshAdmin](https://github.com/ash-project/ash_admin): An admin ui for Ash Resources.
