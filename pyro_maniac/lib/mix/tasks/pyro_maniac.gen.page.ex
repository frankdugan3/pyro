if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.PyroManiac.Gen.Page do
    @shortdoc "Creates the pages of a resource: a list and a record"
    @moduledoc """
    #{@shortdoc}.

        mix pyro_maniac.gen.page Brewery.Production.Supplier
        mix pyro_maniac.gen.page Brewery.Production.Supplier --app BreweryWeb.UI --route /vendors

    The task writes two app components (`~PYRO` pages of the app) for a
    resource with `PyroManiac.Resource`:

      * the list (`<Web>.<Plural>Page`, route `/<plural>`): a `FilterBar`
        over the fields that the read exposes in `filter`, and a
        `DataTable` of the read, sorted by the `default_label`, with a
        `:pm-column` column for each attribute and `belongs_to`; the label
        links to the record page, which opens in a modal over the list;
        New opens the create form;
      * the record (`<Web>.<Singular>Page`, route `/<plural>/:id`): its
        fields as `Value`s, and Edit, which opens the update form. Its URL
        opens it as a full page.

    The forms are the generated ones of the primary create and update
    (`PyroManiac.Resource.Input` picks an input). The read, the create and
    the update are the primary actions; a page leaves out what the resource
    does not expose.

    The pages are written with the components of `pyro_components`
    (`PageHeader`, `FilterBar`, `DataTable`, `Value`, `Button`, `Link`), so
    the app's `libraries` must include `Pyro.Components`. An app with other
    components writes its pages, or its own generator.

    Add the pages to the navigation (`PyroManiac.Navigation`, a `page`
    item) and change them as you like: the generator writes them once.

    ## Options

      * `--app MODULE` - the app (`PyroManiac.App`). Defaults to `<Web>.UI`.
      * `--list MODULE` - the list page. Defaults to `<Web>.<Plural>Page`.
      * `--record MODULE` - the record page. Defaults to `<Web>.<Singular>Page`.
      * `--route PATH` - the route of the list. Defaults to `/<plural>`.
      * `--yes` - write the changes without asking.
    """

    use Igniter.Mix.Task

    @columns 6

    @impl Igniter.Mix.Task
    def info(_argv, _parent) do
      %Igniter.Mix.Task.Info{
        group: :pyro_maniac,
        positional: [:resource],
        schema: [app: :string, list: :string, record: :string, route: :string, yes: :boolean],
        aliases: [y: :yes]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      resource = Igniter.Project.Module.parse(igniter.args.positional.resource)
      opts = igniter.args.options

      with {:ok, page} <- page(igniter, resource, opts),
           :ok <- free(igniter, [page.list, page.record]) do
        igniter
        |> Igniter.Project.Module.create_module(page.list, list(page))
        |> Igniter.Project.Module.create_module(page.record, record(page))
        |> Igniter.add_notice(
          "Add the pages to the navigation: `page #{inspect(page.list)}` in a `PyroManiac.Navigation` module."
        )
      else
        {:error, message} -> Igniter.add_issue(igniter, message)
      end
    end

    # What the pages need of the resource.
    defp page(igniter, resource, opts) do
      Mix.Task.run("compile", [])

      web = Igniter.Libs.Phoenix.web_module(igniter)
      app = module(opts[:app]) || Module.concat(web, UI)

      with :ok <- resource?(resource),
           %{name: read} <- exposed_primary(resource, :read) || {:error, no_read(resource)},
           :ok <- components?(app) do
        plural = plural(resource)
        singular = singular(resource)
        label = PyroManiac.Resource.Info.default_label(resource)
        expose = PyroManiac.Resource.Info.exposed(resource, read)

        {:ok,
         %{
           resource: resource,
           alias: resource |> Module.split() |> List.last(),
           app: app,
           list: module(opts[:list]) || Module.concat(web, "#{Macro.camelize(plural)}Page"),
           record: module(opts[:record]) || Module.concat(web, "#{Macro.camelize(singular)}Page"),
           route: opts[:route] || "/" <> String.replace(plural, "_", "-"),
           plural: plural,
           singular: singular,
           read: read,
           label: label,
           sort:
             label in PyroManiac.Resource.Info.expand_field_list(resource, expose.sort, :sort),
           fields: fields(resource, expose),
           create: exposed_primary(resource, :create),
           update: exposed_primary(resource, :update)
         }}
      end
    end

    defp resource?(resource) do
      if Code.ensure_loaded?(resource) and Ash.Resource.Info.resource?(resource) and
           PyroManiac.Resource in Spark.extensions(resource),
         do: :ok,
         else:
           {:error,
            "#{inspect(resource)} is not an Ash resource with the extension PyroManiac.Resource."}
    end

    defp components?(app) do
      cond do
        not (Code.ensure_loaded?(app) and function_exported?(app, :__pyro_app__, 0)) ->
          {:error, "#{inspect(app)} is not a PyroManiac.App: pass the app with --app."}

        Pyro.Components in Pyro.App.config(app).libraries ->
          :ok

        true ->
          {:error,
           "The pages are written with the components of pyro_components, and #{inspect(app)} does not use them: " <>
             "add Pyro.Components to its `libraries`, or write the pages yourself."}
      end
    end

    defp no_read(resource),
      do:
        "#{inspect(resource)} exposes no primary read: add `expose :read` to its `pyro_maniac` section."

    defp exposed_primary(resource, type) do
      with %{name: name} = action <- Ash.Resource.Info.primary_action(resource, type),
           true <- PyroManiac.Resource.Info.exposed?(resource, name) do
        action
      else
        _ -> nil
      end
    end

    defp free(igniter, modules) do
      case Enum.find(modules, &(Igniter.Project.Module.module_exists(igniter, &1) |> elem(0))) do
        nil ->
          :ok

        module ->
          {:error, "#{inspect(module)} already exists: pass another with --list or --record."}
      end
    end

    defp module(nil), do: nil
    defp module(name), do: Igniter.Project.Module.parse(name)

    # snake_case, the names of the template's variables, whatever the case of
    # the resource's `short_name` and `plural_name` (`:Employee`).
    defp plural(resource) do
      case Ash.Resource.Info.plural_name(resource) do
        nil -> singular(resource) <> "s"
        name -> name |> to_string() |> Macro.underscore()
      end
    end

    defp singular(resource),
      do: resource |> Ash.Resource.Info.short_name() |> to_string() |> Macro.underscore()

    # The columns: the public attributes that the read loads (not the
    # primary key, a list, a map or the key of a `belongs_to`), and the
    # `belongs_to`s, in their order, at most @columns.
    defp fields(resource, expose) do
      loads = PyroManiac.Resource.Info.expand_field_list(resource, expose.loads)
      loaded? = fn name -> name in loads or List.keymember?(loads, name, 0) end

      keys =
        for %{type: :belongs_to, source_attribute: key} <-
              Ash.Resource.Info.relationships(resource),
            do: key

      attributes =
        for %{name: name, primary_key?: false} = a <-
              Ash.Resource.Info.public_attributes(resource),
            name not in keys,
            loaded?.(name),
            kind = PyroManiac.Template.Ash.Schema.kind(a),
            kind not in [:other] and not match?({:array, _}, kind),
            do: {name, kind}

      relationships =
        for %{type: :belongs_to, name: name} <- Ash.Resource.Info.public_relationships(resource),
            loaded?.(name),
            do: {name, :relationship}

      Enum.take(attributes ++ relationships, @columns)
    end

    defp list(p) do
      var = p.plural
      # The row's variable is the singular: a short name (`p`, `a`) may be a
      # name of the generated code.
      row = p.singular
      title = humanize(p.plural)
      sort = if p.sort, do: " sort #{p.label}", else: ""

      create =
        if p.create,
          do: [
            ~s|<Button :pm-run={create(#{p.alias})} :pm-open-in="modal" variant={:solid}>New #{String.downcase(humanize(p.singular))}</Button>|
          ],
          else: []

      # The label links to the record page; a label that is not a column (a
      # calculation) is the first column.
      fields =
        if List.keymember?(p.fields, p.label, 0),
          do: p.fields,
          else: Enum.take([{p.label, :label} | p.fields], @columns)

      columns =
        Enum.map(fields, fn
          {name, _kind} when name == p.label ->
            ~s|<:col :pm-column={:#{name}} :let={#{row}}><Link :pm-to="#{short(p.record)}(id: {#{row}.id})" :pm-open-in="modal">{#{row}.#{name}}</Link></:col>|

          {name, _kind} ->
            ~s|<:col :pm-column={:#{name}} />|
        end)

      """
      @moduledoc \"\"\"
      The #{String.downcase(title)}: a filter bar and a table of them, each
      linked to its page#{if p.create, do: "; New #{String.downcase(humanize(p.singular))} opens the create form", else: ""}.
      \"\"\"
      use #{inspect(p.app)}, :component
      alias #{inspect(p.resource)}
      alias #{inspect(p.record)}

      component :#{page_name(p.list)} do
        route #{inspect(p.route)}
        title(#{inspect(title)})
        authorize_with(#{p.alias})

        template ~PYRO\"\"\"
        <div>
      #{indent(header("title=#{inspect(title)}", create), 4)}
          <FilterBar :pm-bind="f" />
          <DataTable label=#{inspect(title)} :pm-read="#{var} <- #{p.alias}.#{p.read} where {f}#{sort} page 25">
      #{indent(columns, 6)}
          </DataTable>
        </div>
        \"\"\"
      end
      """
    end

    defp record(p) do
      var = p.singular
      title = humanize(p.singular)

      actions =
        if(p.update,
          do: [
            ~s|<Button :pm-run={update(#{var})} :pm-open-in="modal" variant={:solid}>Edit</Button>|
          ],
          else: []
        ) ++
          [
            ~s|<Button :pm-to="#{short(p.list)}">All #{String.downcase(humanize(p.plural))}</Button>|
          ]

      values =
        for {name, kind} <- p.fields do
          ~s|<Value label=#{inspect(humanize(name))}>{#{value(var, name, kind)}}</Value>|
        end

      """
      @moduledoc \"\"\"
      #{article(title)} #{String.downcase(title)}: its fields#{if p.update, do: "; Edit opens the update form", else: ""}.
      \"\"\"
      use #{inspect(p.app)}, :component
      alias #{inspect(p.resource)}
      alias #{inspect(p.list)}

      component :#{page_name(p.record)} do
        route #{inspect(p.route <> "/:id")}
        title(#{inspect(title)})
        authorize_with(#{p.alias})

        template ~PYRO\"\"\"
        <div :pm-get="#{var} <- #{p.alias}.#{p.read} where id == {param(:id)}">
      #{indent(header("title={#{var}.label}", actions), 4)}
      #{indent(values, 4)}
        </div>
        \"\"\"
      end
      """
    end

    defp value(var, name, kind) when kind in [:string, :id], do: "#{var}.#{name}"
    defp value(var, name, _kind), do: "pm_text(#{var}.#{name})"

    defp indent(lines, n), do: Enum.map_join(lines, "\n", &(String.duplicate(" ", n) <> &1))

    # A `PageHeader`, with its `:actions` slot when there are actions.
    defp header(title, []), do: ["<PageHeader #{title} />"]

    defp header(title, actions),
      do:
        ["<PageHeader #{title}>", "  <:actions>"] ++
          Enum.map(actions, &("    " <> &1)) ++ ["  </:actions>", "</PageHeader>"]

    defp article(word),
      do: if(String.match?(word, ~r/^[aeiouAEIOU]/), do: "An", else: "A")

    defp short(module), do: module |> Module.split() |> List.last()

    defp page_name(module), do: module |> short() |> Macro.underscore() |> String.to_atom()

    defp humanize(name) do
      name
      |> to_string()
      |> String.replace("_", " ")
      |> String.trim_trailing("?")
      |> String.capitalize()
    end
  end
else
  defmodule Mix.Tasks.PyroManiac.Gen.Page do
    @shortdoc "Creates the pages of a resource: a list and a record"
    @moduledoc "#{@shortdoc}. It needs the `igniter` package."
    use Mix.Task

    @impl Mix.Task
    def run(_argv) do
      Mix.raise("""
      mix pyro_maniac.gen.page needs igniter. Add it to the project:

          {:igniter, "~> 0.8", only: [:dev, :test]}
      """)
    end
  end
end
