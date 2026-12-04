defmodule Pyro.Emitter.LiveView.HookTest do
  use ExUnit.Case, async: true

  alias Pyro.Emitter.LiveView.Hook
  alias Pyro.IR

  # A controller that reads a list of typed maps: the hook's JSON gives its
  # members camelCase keys, as Solid's props have them.
  defp component do
    item =
      {:map,
       [
         id: :string,
         body_html: {:optional, :string},
         reply: {:optional, {:map, [author_name: :string, at: :integer]}},
         tags: {:list, :string}
       ]}

    %IR.Component{
      module: __MODULE__,
      name: :ex_members,
      root_class: "pyro-ex-members",
      controller: %{path: "x.ts", source: "", exports: [], props: [:items, :label], emits: []},
      props: [
        %IR.Prop{name: :items, type: {:list, item}, default: []},
        %IR.Prop{name: :label, type: :string, required: true}
      ]
    }
  end

  test "the props JSON renames the members of typed maps" do
    attrs = Hook.root_attrs(component())

    assert Enum.find(attrs, &String.starts_with?(&1, "data-props")) ==
             ~s|data-props={JSON.encode!(%{"items" => camel_members(@items, hook_members(:items)), "label" => @label})}|
  end

  test "camel_members renames the declared keys, down lists and maps" do
    source = """
    defmodule Pyro.Emitter.LiveView.HookTest.Members do
      def run(items), do: camel_members(items, hook_members(:items))
      #{Hook.functions(component())}
    end
    """

    [{module, _}] = Code.compile_string(source)

    items = [
      %{
        id: "1",
        body_html: "<p>Hi</p>",
        reply: %{author_name: "Ana", at: 1},
        tags: ["a"],
        extra: 2
      },
      %{id: "2", reply: nil, tags: []}
    ]

    assert module.run(items) == [
             %{
               :id => "1",
               "bodyHtml" => "<p>Hi</p>",
               "reply" => %{"authorName" => "Ana", :at => 1},
               :tags => ["a"],
               :extra => 2
             },
             %{:id => "2", "reply" => nil, :tags => []}
           ]

    assert module.run(nil) == nil
  end

  test "a component without such members gets no functions" do
    c = %{component() | props: [%IR.Prop{name: :items, type: {:list, :string}}]}
    assert Hook.functions(c) == ""
  end
end
