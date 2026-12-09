defmodule PyroManiac.Template.Ash.Workflow do
  @moduledoc """
  The check of `:pm-workflow` (`PyroManiac.Template.Ash`): the states of a
  record's state machine (AshStateMachine, or AshWorkflow, which builds on
  it) as the steps of a Steps.

      <Steps label="Status" :pm-workflow={recipe} />

  The check writes one Step for each state of the main line
  (`PyroManiac.Workflow.line/3`): the states before the record's state are
  complete, its state current, the others upcoming. A state off the line (a
  shipment's "rejected") shows only while it is the record's state, after
  the state that leads to it, and the line's states after that one hide.
  Each Step's label is the state's label (an enum's `label/1`, else the
  state in words). The template reads the record's state, so every read of
  the record loads it. The actions stay the template's (`:pm-run` hides the
  transitions that the state does not allow).
  """

  alias Pyro.Template.{Attr, Component, Directive, Expr, If, Text, Types}
  alias PyroManiac.Template.Ash.{Boards, Schema}

  defp err(%{line: l, column: c}, message), do: %{line: l, column: c, message: message}

  @doc "Checks `:pm-workflow={record}` on a Steps."
  def check(%Directive{value: {:workflow, _resource}}, node, _env), do: {:ok, node}

  def check(%Directive{value: %Expr{} = e} = d, %Component{} = node, env) do
    with {:ok, member} <- member(d, node, env),
         :ok <- no_steps(d, node, member),
         {:ok, %Expr{typed: typed}} <- type(e, env),
         {:ok, resource} <- record_resource(d, typed),
         {:ok, state, {path, aside}} <- machine(d, resource) do
      attribute = Ash.Resource.Info.attribute(resource, state)
      ref = "#{String.trim(e.source || d.raw)}.#{state}"

      steps =
        for {s, i} <- Enum.with_index(path),
            step <- [
              path_step(s, i, path, aside, ref, attribute, member, d)
              | asides(s, aside, ref, attribute, member, d)
            ],
            do: step

      {:ok,
       Pyro.Template.Extension.put(%{node | children: steps}, %{d | value: {:workflow, resource}})}
    end
  end

  def check(d, _node, _env),
    do:
      {:error,
       [
         err(
           d,
           "`:pm-workflow` takes a record, on a Steps: `<Steps label=\"Status\" :pm-workflow={recipe} />`."
         )
       ]}

  # A state of the line: current, complete when the record is past it, else
  # upcoming; hidden when the record's state left the line before it.
  defp path_step(state, i, path, aside, ref, attribute, member, d) do
    later =
      Enum.drop(path, i + 1) ++ for({o, at} <- aside, at != nil and index(path, at) >= i, do: o)

    before = for {o, at} <- aside, at == nil or index(path, at) < i, do: o

    status =
      "if #{ref} == #{inspect(state)}, do: :current, else: " <>
        if(later == [],
          do: ":upcoming",
          else: "if(#{ref} in #{inspect(later)}, do: :complete, else: :upcoming)"
        )

    step = step(state, status, attribute, member, d)

    if before == [],
      do: step,
      else: %If{condition: expr("#{ref} not in #{inspect(before)}", d), then: step}
  end

  defp asides(state, aside, ref, attribute, member, d),
    do: for({o, ^state} <- aside, do: aside_step(o, ref, attribute, member, d))

  defp aside_step(state, ref, attribute, member, d),
    do: %If{
      condition: expr("#{ref} == #{inspect(state)}", d),
      then: step(state, ":current", attribute, member, d)
    }

  defp index(path, state), do: Enum.find_index(path, &(&1 == state))

  defp step(state, status, attribute, member, d) do
    %Component{
      module: member,
      name: inspect(member) |> String.split(".") |> List.last(),
      line: d.line,
      column: d.column,
      attrs: [
        %Attr{name: "value", value: {:string, to_string(state)}, line: d.line, column: d.column},
        %Attr{name: "status", value: expr(status, d), line: d.line, column: d.column}
      ],
      children: [
        %Text{text: Boards.value_label(attribute, state), line: d.line, column: d.column}
      ]
    }
  end

  defp expr(source, d) do
    quoted = Code.string_to_quoted!(source, line: d.line, column: d.column, columns: true)
    %Expr{quoted: quoted, source: source, line: d.line, column: d.column}
  end

  # The member of the component's family with a `value` and a `status`
  # (Steps' Step).
  defp member(d, node, env) do
    ir = env[:component] && env.component.(node.module)
    name = inspect(node.module) |> String.split(".") |> List.last()

    member =
      ir &&
        Enum.find_value(ir.slots, fn slot ->
          with m when m != nil <- slot.member,
               %{} = mir <- env.component.(m),
               true <- Enum.any?(mir.props, &(&1.name == :value)),
               true <- Enum.any?(mir.props, &(&1.name == :status)),
               do: m,
               else: (_ -> nil)
        end)

    if member,
      do: {:ok, member},
      else:
        {:error,
         [
           err(
             d,
             "`:pm-workflow` fills the steps of a Steps; #{name} has no member with a `value` and a `status`."
           )
         ]}
  end

  defp no_steps(d, node, member) do
    if Enum.any?(node.children, &match?(%Component{module: ^member}, &1)),
      do: {:error, [err(d, "`:pm-workflow` writes the steps; remove the Step children.")]},
      else: :ok
  end

  defp type(e, env) do
    case Types.type_expr(e, env) do
      {:ok, te} -> {:ok, te}
      {:error, error} -> {:error, [error]}
    end
  end

  defp record_resource(d, typed) do
    case Schema.resource_of(Types.type_of(typed)) do
      nil ->
        {:error,
         [
           err(
             d,
             "`:pm-workflow` takes a record of a resource: the record of a `:pm-get` (`:pm-workflow={recipe}`)."
           )
         ]}

      resource ->
        {:ok, resource}
    end
  end

  defp machine(d, resource) do
    case {PyroManiac.Workflow.state_attribute(resource), PyroManiac.Workflow.steps(resource)} do
      {state, {_, _} = steps} when state != nil ->
        {:ok, state, steps}

      _ ->
        {:error,
         [
           err(
             d,
             "#{Schema.short(resource)} has no state machine: add AshStateMachine (or AshWorkflow) to its extensions."
           )
         ]}
    end
  end
end
