defmodule PyroManiac.Workflow do
  @moduledoc """
  The workflow of a resource: [AshWorkflow](https://hex.pm/packages/ash_workflow)
  or [AshStateMachine](https://hexdocs.pm/ash_state_machine). Both are
  optional: PyroManiac does not depend on them.
  """
  @moduledoc group: "PyroManiac"

  @ash_workflow_loads [:current_step, :steps, :available_actions, :pending_deadlines]

  @doc """
  The workflow extension of a resource: `:ash_workflow`,
  `:ash_state_machine`, or `nil`. AshWorkflow adds AshStateMachine, so it
  comes first.
  """

  def engine(resource) do
    extensions = Spark.extensions(resource)

    cond do
      AshWorkflow in extensions -> :ash_workflow
      AshStateMachine in extensions -> :ash_state_machine
      true -> nil
    end
  rescue
    _ -> nil
  end

  @doc "The state attribute of a resource with a state machine, or `nil`."

  def state_attribute(resource) do
    if engine(resource),
      do: state_machine_info().state_machine_state_attribute!(resource)
  rescue
    _ -> nil
  end

  @doc "The states of the state machine of a resource, or `[]`."

  def states(resource) do
    if engine(resource),
      do: state_machine_info().state_machine_all_states(resource),
      else: []
  rescue
    _ -> []
  end

  @doc """
  The fields that a workflow view loads: the state, and with AshWorkflow
  its calculations (`:current_step`, `:steps`, `:available_actions`,
  `:pending_deadlines`) that the resource has.
  """

  def loads(resource) do
    state = List.wrap(state_attribute(resource))

    calculations =
      if engine(resource) == :ash_workflow,
        do: Enum.filter(@ash_workflow_loads, &Ash.Resource.Info.calculation(resource, &1)),
        else: []

    state ++ calculations
  end

  @doc """
  The states of a state machine as steps, for a display in order:
  `{path, aside}`. `path` is the main line from the first initial state:
  each state goes on to the first state that its transitions reach and
  that is not on the line yet, preferring a state that goes on (so an
  approval goes to "approved", not to the terminal "rejected"). `aside`
  holds the other states, each `{state, after}`: the last state of the
  line that a transition leaves for it (`nil`: none).

      iex> PyroManiac.Workflow.line([:draft], [{[:draft], [:active]}, {[:active], [:retired]}, {[:active, :retired], [:draft]}], [:draft, :active, :retired])
      {[:draft, :active, :retired], []}

      iex> PyroManiac.Workflow.line([:draft], [{[:a], [:no]}, {[:a], [:yes]}, {[:draft], [:a]}, {[:yes], [:done]}], [:draft, :a, :yes, :no, :done])
      {[:draft, :a, :yes, :done], [no: :a]}
  """
  def line(initial, transitions, all) do
    first = List.first(initial) || List.first(all)
    path = walk([first], transitions)

    aside =
      for state <- all, state not in path do
        {state, path |> Enum.filter(&leads?(transitions, &1, state)) |> List.last()}
      end

    {path, aside}
  end

  defp leads?(transitions, from, to),
    do: Enum.any?(transitions, fn {f, t} -> to in t and (from in f or :* in f) end)

  defp goes_on?(transitions, path, state),
    do:
      Enum.any?(transitions, fn {f, t} ->
        state in f and Enum.any?(t, &(&1 not in [state | path]))
      end)

  defp walk(path, transitions) do
    current = List.last(path)

    nexts =
      for {from, to} <- transitions,
          current in from or :* in from,
          state <- to,
          state not in path,
          uniq: true,
          do: state

    case Enum.find(nexts, &goes_on?(transitions, path, &1)) || List.first(nexts) do
      nil -> path
      next -> walk(path ++ [next], transitions)
    end
  end

  @doc """
  The steps of the state machine of a resource (`line/3`): `{path, aside}`,
  or `nil` without one.
  """
  def steps(resource) do
    if state_attribute(resource) do
      info = state_machine_info()

      transitions =
        resource
        |> info.state_machine_transitions()
        |> Enum.map(&{List.wrap(&1.from), List.wrap(&1.to)})

      line(info.state_machine_initial_states!(resource), transitions, states(resource))
    end
  rescue
    _ -> nil
  end

  # A variable module: AshStateMachine is optional, so it is not a
  # compile-time reference.
  defp state_machine_info, do: Module.concat([AshStateMachine, Info])
end
