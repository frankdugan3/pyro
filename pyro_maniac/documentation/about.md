# About

PyroManiac is a declarative, framework-agnostic UI layer for Ash Framework
resources. It uses [Spark](https://hexdocs.pm/spark) extensions to prepare
the resources for a UI at build time, and gives renderers what they need
at runtime.

## What it is

- Resource and navigation extensions — `PyroManiac.Resource`, `PyroManiac.Navigation`, `PyroManiac.KanBan` (and `PyroManiac.KanBan.Lanes` for dynamic lanes), `PyroManiac.Ordering`, `PyroManiac.FilterPresets`
- Runtime helpers — the state of a list (`PyroManiac.ListState`, `PyroManiac.FilterChips`), bulk actions (`PyroManiac.Bulk`), realtime and presence (`PyroManiac.SubscriptionManager`), and the `*.Info` modules per extension

The pages of an app are `~PYRO` app components, with Ash in the template
language: the `:pm-` directives of `PyroManiac.Template.Ash`
([Pages with directives](templates.md), [the cheatsheet](directives.cheatmd)).

## What it is not

PyroManiac does not render anything by itself. Rendering, routing, and
real-time wiring are the responsibility of a separate renderer library.
Pair PyroManiac with the renderer for your stack.

## Why

The default model in most web frameworks is to scaffold UI code, then
customize it. That trades repetition for control and ages poorly: the
copy-pasted boilerplate drifts from any upstream improvement, and small
schema changes ripple through every page.

PyroManiac inverts that: declare the UI as data on the resource, validate
it at compile time, and let the renderer turn it into pixels. Resource
changes and DSL changes both surface as compile errors instead of subtle
runtime drift.

## Getting started

Follow the [Get Started](get-started.html) guide.
