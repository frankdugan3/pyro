# Get Started

This guide walks through installing PyroManiac, preparing an Ash resource
for a UI, and declaring the navigation. It assumes you already have an
Ash project (~> 3.20) with at least one resource.

## 1. Add the dependency

```elixir
def deps do
  [
    {:pyro_maniac, "~> 0.1"},
    {:ash, "~> 3.20"}
  ]
end
```

PyroManiac is the DSL layer only. To actually render anything you also
need a renderer library. Add the renderer for your stack and follow its
installation guide.

## 2. Configure the formatter

In `.formatter.exs`:

```elixir
[
  import_deps: [:pyro_maniac, :ash],
  plugins: [Spark.Formatter]
]
```

## 3. Add the `PyroManiac.Resource` extension to each resource

Every resource that a UI shows uses the `PyroManiac.Resource` extension,
declares a `default_label`, and exposes the actions and fields that the
UI uses:

```elixir
defmodule Brewery.Recipe do
  use Ash.Resource,
    domain: Brewery.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [PyroManiac.Resource]

  pyro_maniac do
    default_label :name

    realtime do
      mode :auto
    end

    expose :read do
      loads [:name, :style, :status, :description, :target_abv, :target_og, :target_fg]
      filter [:name, :style, :status]
      sort [:name, :style, :status]
    end

    expose [:create, :update]
  end

  # ... attributes, actions, etc.
end
```

The `default_label` is the field renderers use as the human-readable name
for a record (in dropdowns, breadcrumbs, etc.). It can be any attribute,
calculation, or aggregate.

The `expose` entities are the **surface** of the resource: a UI can use
only the exposed actions and fields. Refer to
[The surface](surface.md).

## 4. (Optional) Define navigation

If your app needs a sidebar or top-nav, declare it once with
`PyroManiac.Navigation`:

```elixir
defmodule BreweryWeb.Navigation do
  use PyroManiac.Navigation

  nav do
    item :home do
      path "/"
      module BreweryWeb.HomeLive
    end

    group :brewery do
      label "Brewery"
      icon :beer

      item :recipes do
        page BreweryWeb.RecipeLive
      end
    end
  end
end
```

A `page` item opens the route of its page (`route/0`), so it has no `path`; a
`module` item has a `path`. Groups are not part of a route, and no two
routes overlap. The compiled module exposes the navigation tree and a
route manifest via `PyroManiac.Navigation.Info`. A `command_palette` section adds a palette
that finds the navigation items and your own `command` entities, opened
with `mod+k`:

```elixir
command_palette do
  command :new_recipe do
    label "New recipe"
    page BreweryWeb.RecipeLive
    path "/recipes?new"
  end
end
```

## 5. Write the pages

The pages of an app are `~PYRO` app components with a route, whose
templates read and change the resources through the directives of
`PyroManiac.Template.Ash` (`:pm-read`, `:pm-run`, `:pm-form`, ...). Start
with the pages of a resource:

```sh
mix pyro_maniac.gen.page Brewery.Production.Supplier
```

It writes a list page (a FilterBar and a DataTable) and a record page,
which you change as you like. [Pages with directives](../templates.md)
walks through a page, and the [cheatsheet](../directives.cheatmd) lists
every directive.

## 6. Wire up the renderer

Install your renderer library (`pyro_maniac_solid`) and follow its
instructions to render the pages and the navigation and connect the
runtime (PubSub, presence, scope).
