# Pyro workspace

This repository is a poncho: sibling Mix projects linked by path
dependencies.

| Project | Contents |
| --- | --- |
| `pyro/` | The component DSL, the design layer, the CSS DSL, the IR, the emitters and `mix pyro.gen` |
| `pyro_components/` | The Pyro components and their design file (`design.json`) |
| `pyro_solid/` | The Solid emitter and its tests |
| `pyro_studio/` | The previewer and the MCP server, for development only |
| `demos/brewery/` | The Brewery demo: one Phoenix, Ash and Postgres app with the same site in every framework, and the lab of integration tests |
| `pyro_maniac/` | Ash resource UI built on Pyro |
| `dist/` | Generated output. Do not edit it. `dist/live` is the LiveView package. |

## Generate the components

```sh
cd pyro_components
mix pyro.gen
```

## Run Studio

```sh
cd pyro_studio
mix phx.server
```

Studio listens on <http://127.0.0.1:4242>. It runs `mix pyro.gen` when a
file in `pyro_components/lib` changes. To take screenshots, click *Enable
capture* in Studio and share the Studio tab. The browser captures the
previews and uploads them to Studio.

## Drive a coding agent from Studio

Studio runs a coding agent over the Agent Client Protocol (ACP). Configure
it for your machine in `pyro_studio/config/local.exs`, which is not
committed (see `Pyro.Studio.Agent` and `pyro_studio/README.md`):

```elixir
import Config

config :pyro_studio, :agent,
  adapter: Arbor.ACP.Adapters.ClaudeSDK,
  adapter_opts: [cli_path: "/path/to/claude"]
```

Any agent that speaks ACP works with `command: [...]` instead. Studio starts
the agent with the first request and gives it the Studio MCP tools. The Fix,
Review and Ask buttons in Studio, annotations and new-component prompts
become prompts, one at a time; the agent's messages, the tools it runs and
its permission requests appear in the agent panel. *Cancel* withdraws a
request. To annotate, hold Alt over a preview, click an element or drag a
region, and type a comment; it goes to the agent with the element context
and a picture.

`.mcp.json` also registers `pyro-studio` for an agent that you run yourself
in this directory.

## Run the Brewery demo

Brewery (`demos/brewery`) is a PyroManiac app with the Solid renderer: its
pages render the generated Pyro components (`@pyro/solid` from
`dist/solid`), so run `mix pyro.gen` in `pyro_components` first. It needs
PostgreSQL (`postgres`/`postgres`).

```sh
cd demos/brewery
mix setup        # deps, npm install, the database, the seeds, the build
mix phx.server   # http://localhost:4100
```

Its browser tests run headless Chromium through Playwright; the tasks are in
its `mise.toml` (`mise run test:browser`). `demos/brewery/README.md` has the
users, the layout and the tests.

## Read the component docs

```sh
cd pyro_components
mix docs
```

Each component page shows its stories, with the baselines that you accepted
in Studio as pictures.

## Check everything

```sh
bin/check
```
