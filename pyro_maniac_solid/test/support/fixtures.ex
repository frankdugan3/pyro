defmodule PyroManiac.Solid.Test.Widget do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  typescript do
    type_name("Widget")
  end

  ets do
    private? true
  end

  pyro_maniac do
    default_label :name
    expose :read
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
  end
end

defmodule PyroManiac.Solid.Test.Role do
  @moduledoc false
  use Ash.Type.Enum,
    values: [
      brewer: [label: "Brewer", description: "Brews the batches."],
      manager: [label: "Manager", description: "Plans the production."]
    ]
end

defmodule PyroManiac.Solid.Test.Staff do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  typescript do
    type_name("Staff")
  end

  ets do
    private? true
  end

  pyro_maniac do
    default_label :name

    expose :read do
      loads [:*]
      filter [:*]
      sort [:*]
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true

    attribute :role, PyroManiac.Solid.Test.Role,
      allow_nil?: false,
      default: :brewer,
      public?: true

    attribute :active, :boolean, allow_nil?: false, default: true, public?: true
    attribute :pin, :string, public?: true, sensitive?: true
  end
end

defmodule PyroManiac.Solid.Test.Style do
  @moduledoc false
  use Ash.Type.Enum,
    values: [ipa: [label: "IPA"], stout: [label: "Stout"], lager: [label: "Lager"]]
end

defmodule PyroManiac.Solid.Test.Recipe do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  typescript do
    type_name("Recipe")
  end

  ets do
    private? true
  end

  pyro_maniac do
    default_label :name

    expose :read do
      loads [:*, :batches]
      filter [:*]
      sort [:*]
    end

    expose [:create, :update, :destroy]
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:name, :style, :description]
    end

    update :update do
      primary? true
      accept [:name, :style, :description]
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :style, PyroManiac.Solid.Test.Style, allow_nil?: false, default: :ipa, public?: true
    attribute :description, :string, public?: true
  end

  relationships do
    has_many :batches, PyroManiac.Solid.Test.Batch, public?: true
  end

  aggregates do
    count :batch_count, :batches, public?: true
  end
end

defmodule PyroManiac.Solid.Test.BatchStatus do
  @moduledoc false
  use Ash.Type.Enum,
    values: [
      planned: [label: "Planned"],
      brewing: [label: "Brewing"],
      complete: [label: "Complete"]
    ]
end

defmodule PyroManiac.Solid.Test.Batch do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, PyroManiac.KanBan, AshTypescript.Resource]

  typescript do
    type_name("Batch")
  end

  ets do
    private? true
  end

  pyro_maniac do
    default_label :batch_number

    expose [:read, :kanban_read] do
      loads [:*, :recipe, :brewer]
      filter [:*, :recipe, :brewer]
      sort [:*, :recipe, :brewer]
    end

    expose [:create, :destroy, :start_brewing, :move_card] do
      loads [:*, :recipe, :brewer]
    end

    expose :update do
      loads [:*, :recipe, :brewer]
      bulk?(true)
    end
  end

  kan_ban do
    lane :status
    priority :kanban_priority
    count? true
    per_lane 10
    move_action :move_card
    read_action :kanban_read
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:batch_number, :status, :brew_date, :package_date, :notes, :recipe_id, :brewer_id]
    end

    update :update do
      primary? true
      accept [:batch_number, :status, :brew_date, :package_date, :notes, :recipe_id, :brewer_id]
    end

    update :start_brewing do
      accept []
      change set_attribute(:status, :brewing)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :batch_number, :string, allow_nil?: false, public?: true

    attribute :status, PyroManiac.Solid.Test.BatchStatus,
      allow_nil?: false,
      default: :planned,
      public?: true

    attribute :brew_date, :date, public?: true
    attribute :package_date, :date, public?: true
    attribute :notes, :string, public?: true
  end

  relationships do
    belongs_to :recipe, PyroManiac.Solid.Test.Recipe, allow_nil?: false, public?: true
    belongs_to :brewer, PyroManiac.Solid.Test.Staff, public?: true
  end

  calculations do
    calculate :late?, :boolean, expr(status != :complete), public?: true
  end
end

defmodule PyroManiac.Solid.Test.Category do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource]

  typescript do
    type_name("Category")
  end

  ets do
    private? true
  end

  pyro_maniac do
    default_label :name

    expose :read do
      loads [:*, :parent]
      filter [:*]
      sort [:*]
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :parent, __MODULE__, public?: true
  end
end

# The pages of the navigation: modules with `route/0` (and optionally
# `authorize_with/0`), as `PyroManiac.Navigation.Page` reads them.
defmodule PyroManiac.Solid.Test.WidgetsPage do
  @moduledoc false
  def route, do: "/widgets"
  def authorize_with, do: {PyroManiac.Solid.Test.Widget, :read}
end

defmodule PyroManiac.Solid.Test.RecipesPage do
  @moduledoc false
  def route, do: "/recipes"
  def authorize_with, do: {PyroManiac.Solid.Test.Recipe, :read}
end

defmodule PyroManiac.Solid.Test.BatchesPage do
  @moduledoc false
  def route, do: "/batches"
  def authorize_with, do: {PyroManiac.Solid.Test.Batch, :read}
end

defmodule PyroManiac.Solid.Test.Navigation do
  @moduledoc false
  use PyroManiac.Navigation

  nav do
    item :home do
      path "/"
      module PyroManiac.Solid.Test.Other
    end

    group :production do
      label "Production"
      icon :beer

      item :batches do
        page PyroManiac.Solid.Test.BatchesPage

        count PyroManiac.Solid.Test.Batch do
          filter expr(status == :complete)
          label "complete"
          decoration :warning
        end
      end

      item :recipes do
        page PyroManiac.Solid.Test.RecipesPage
        decoration :info
      end
    end

    item :docs do
      href "https://example.com/docs"
      label "Docs"
    end
  end

  command_palette do
    command :new_batch do
      label "New batch"
      group "Batches"
      keywords ["brew"]
      page PyroManiac.Solid.Test.BatchesPage
      path "/batches?new"
    end
  end
end

# A page item with an `authorizer`: only an admin opens the widgets page; a
# server route (a `module` item, not a PyroManiac page).
defmodule PyroManiac.Solid.Test.GuardedNavigation do
  @moduledoc false
  use PyroManiac.Navigation

  nav do
    item :widgets do
      page PyroManiac.Solid.Test.WidgetsPage
      authorizer &PyroManiac.Solid.Test.GuardedNavigation.admin?/1
    end

    item :live do
      path "/live/dashboard"
      module PyroManiac.Solid.Test.DashboardLive
    end
  end

  command_palette do
    command :live_dashboard do
      label "Live dashboard"
      module PyroManiac.Solid.Test.DashboardLive
      path "/live/dashboard"
    end
  end

  def admin?(actor), do: match?(%{admin?: true}, actor)
end

# A LiveView of the server (Phoenix.LiveView defines `__live__/0`).
defmodule PyroManiac.Solid.Test.DashboardLive do
  @moduledoc false
  def __live__, do: %{kind: :view}
end

defmodule PyroManiac.Solid.Test.Other do
  @moduledoc false
end

defmodule PyroManiac.Solid.Test.Keg do
  @moduledoc false
  use Ash.Resource,
    domain: PyroManiac.Solid.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [PyroManiac.Resource, AshTypescript.Resource, AshStateMachine]

  typescript do
    type_name("Keg")
  end

  ets do
    private? true
  end

  state_machine do
    initial_states([:empty])
    default_initial_state(:empty)

    transitions do
      transition(:fill, from: :empty, to: :filled)
      transition(:drain, from: :filled, to: :empty)
    end
  end

  pyro_maniac do
    default_label :code

    expose :read do
      loads [:*]
      filter [:*]
      sort [:*]
    end

    expose [:fill, :drain]
  end

  actions do
    defaults [:read, create: [:code]]

    update :fill do
      change transition_state(:filled)
    end

    update :drain do
      change transition_state(:empty)
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :code, :string, allow_nil?: false, public?: true
  end
end
