defmodule PyroManiac.App do
  @moduledoc """
  An app of pyro_maniac: a `Pyro.App` whose components have Ash in their
  templates (`PyroManiac.Template.Ash`) and may be pages that the
  navigation authorizes (`PyroManiac.Page`).

      defmodule MyAppWeb.UI do
        use PyroManiac.App,
          libraries: [Pyro.Components],
          design: "assets/design.json",
          frameworks: [:solid],
          solid_output: "assets/src/pyro_maniac"
      end

  It takes the options of `Pyro.App` and adds `PyroManiac.Template.Ash` to
  the `template_extensions`. `use MyAppWeb.UI, :component` makes an app
  component with the Ash directives, a page's `route`, `title` and
  `description` (Pyro's), and `authorize_with` (`PyroManiac.Page`):

      defmodule MyAppWeb.BatchPage do
        use MyAppWeb.UI, :component
        alias MyApp.Production.Batch

        component :batch_page do
          route "/batches/:id"
          title "Batch"
          authorize_with Batch, :read

          template ~PYRO\"\"\"
          <div :pm-get="batch <- Batch.read where id == {param(:id)}">...</div>
          \"\"\"
        end
      end

  ## The actor

  `actor:` names the resource of the session's user, the actor of Ash
  (`actor: MyApp.Accounts.User`). Every template of the app then reads it
  as `actor`: a record of the resource's public fields, or nil when no one
  is signed in:

      <Menu :if={actor != nil} label={actor.name}>...</Menu>

  The server gives it to the client: `actor/2` is the actor as the client
  reads it, which the page that loads the app embeds and gives the
  provider (`actor` of `PyroManiacProvider`).

  `mix compile` writes the Solid files with Pyro's compiler (`compilers:
  Mix.compilers() ++ [:pyro]`, `Mix.Tasks.Compile.Pyro`): a `.tsx` and a
  `.css` per component, and `routes.tsx`, the pages for the app's router.
  """

  @doc false
  defmacro __using__(opts) do
    {own, opts} = Keyword.split(opts, [:actor])

    opts =
      opts
      |> Keyword.update(:extra, own, &Keyword.merge(&1, own))
      |> Keyword.update(
        :template_extensions,
        [PyroManiac.Template.Ash],
        &Enum.uniq([PyroManiac.Template.Ash | &1])
      )

    quote do
      use Pyro.App, unquote(opts)

      @doc """
      `use #{inspect(__MODULE__)}, :component` makes an app component with
      Ash in its templates (`PyroManiac.App`).
      """
      defmacro __using__(:component), do: PyroManiac.App.__component__(__MODULE__)
      defmacro __using__(which), do: super(which)
    end
  end

  @doc "The resource of the actor of `app` (its `actor:` option), or nil."
  def actor_resource(app), do: Pyro.App.config(app).extra[:actor]

  @doc """
  The actor as the templates of `app` read it (`actor`): a map of the
  public fields of the app's actor resource
  (`PyroManiac.Types.record_fields/1`) by their client names, ready for
  JSON; nil for nil. A nil field is left out: the templates read nil as
  `undefined`, and so is a field of records or maps (an embedded resource).
  The calculations and aggregates are loaded with the user as the actor.
  """
  def actor(_app, nil), do: nil

  def actor(app, user) do
    resource = actor_resource(app) || user.__struct__
    fields = actor_fields(resource)
    loads = for {name, _} <- fields, not attribute?(resource, name), do: name
    user = if loads == [], do: user, else: Ash.load!(user, loads, actor: user)

    for {name, _type} <- fields,
        value = client_value(Map.get(user, name)),
        value != nil,
        into: %{},
        do: {Pyro.IR.Names.camel(name), value}
  end

  @doc """
  The fields of the actor that the templates read (`actor`): the readable
  fields of `resource` (`PyroManiac.Types.record_fields/1`) without the
  fields of records or maps (an embedded resource).
  """
  def actor_fields(resource),
    do: Enum.reject(PyroManiac.Types.record_fields(resource), &nested?(elem(&1, 1)))

  defp attribute?(resource, name), do: Ash.Resource.Info.attribute(resource, name) != nil

  defp nested?({:optional, t}), do: nested?(t)
  defp nested?({:list, t}), do: nested?(t)
  defp nested?({:map, _}), do: true
  defp nested?(_), do: false

  defp client_value(%Ash.CiString{} = s), do: to_string(s)
  defp client_value(value), do: value

  @doc false
  def __component__(app) do
    config = Pyro.App.config(app)

    quote do
      use Pyro.Component,
        design: unquote(config.design),
        libraries: unquote(config.libraries),
        template_extensions: unquote(config.template_extensions),
        app: unquote(app),
        extensions: [PyroManiac.Page]
    end
  end
end
