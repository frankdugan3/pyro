defmodule PyroManiac.Template.Ash.SolidCall do
  @moduledoc """
  The Solid lowering of `:pm-call` (`PyroManiac.Template.Ash.Call`), through
  `createCall` of `pyro-maniac-solid`:

      const callL4C9 = pyroCreateCall<{ late: number; volume: string }>({
        action: "statsBatches",
        resource: "MyApp.Batch",
        fields: ["late", "volume"],
        input: () => ({ days: 7 }),
        realtime: true,
        channel: "MyAppWeb.TodayPage",
      });
      const callL4C9Value = () => callL4C9.data();

  The type argument is the TypeScript type of the action's `returns` (an
  `:integer` is `number`); without one, the value is `unknown`. The name
  reads `callL4C9Value()` in the whole template.
  """

  alias Pyro.Template.Directive
  alias PyroManiac.Template.Ash.{Call, Query, Solid, SolidLive}

  @doc "The accessor of the name of a `:pm-call` in the whole template."
  def bound(%Directive{value: %Query{kind: :call, name: name}} = d)
      when is_atom(name) and name != nil,
      do: %{name => value_const(d)}

  def bound(_d), do: %{}

  @doc "Lowers `:pm-call`."
  def lower(%Directive{value: %Query{kind: :call, resolved: %{} = r} = q} = d, node, ctx) do
    name = Solid.const(d)
    fields = Call.fields(r.returns, r.constraints)
    type = Call.type(r.returns, r.constraints)
    generic = if type, do: "<#{Solid.ts_type(type)}>", else: ""

    options =
      [
        ~s(action: #{Jason.encode!(r.rpc)}),
        ~s(resource: #{Jason.encode!(inspect(r.resource))})
      ] ++
        if(fields, do: ["fields: " <> Jason.encode!(fields)], else: []) ++
        Solid.input_options(q, ctx) ++
        Solid.wait_options(d, q, ctx) ++
        ["realtime: true", "channel: #{Jason.encode!(SolidLive.channel(ctx))}"]

    lines =
      ["const #{name} = pyroCreateCall#{generic}({"] ++
        Enum.map(options, &"  #{&1},") ++
        ["});", "const #{value_const(d)} = () => #{name}.data();"]

    %{
      node: node,
      setup: lines,
      imports: [~s(import { createCall } from "#{Solid.package()}";)]
    }
  end

  def lower(_d, node, _ctx), do: %{node: node}

  defp value_const(d), do: Solid.const(d) <> "Value"
end
