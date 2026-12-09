defmodule BreweryWeb.CellarTaskPage do
  @moduledoc """
  A task of the cellar: its priority, its lane, its assignee and its due
  day, with the other users who have it open. It follows the task's
  changes (`:realtime` on the `:get`): a move on the board or an edit by
  someone else shows at once. From the cellar's board it opens as a modal.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.CellarTask
  alias BreweryWeb.CellarPage

  component :cellar_task_page do
    route "/cellar/:id"
    title("Cellar task")
    description "A task of the cellar."
    authorize_with(CellarTask)

    template ~PYRO"""
    <div :get="task <- CellarTask.read where id == {param(:id)}" :realtime="update replace, destroy remove">
      <PageHeader title={task.title}>
        <:meta>
          <Badge>{text(task.priority)}</Badge>
          <span :if={task.stage != nil} data-part="stage">{task.stage.name}</span>
          <span :if={task.assignee != nil} data-part="assignee">{task.assignee.name}</span>
          <span :if={task.due_on != nil} data-part="due">{task.due_on}</span>
          <span :if={task.starts_at != nil} data-part="starts">{text(task.starts_at)}</span>
          <span :if={task.ends_at != nil} data-part="ends">{text(task.ends_at)}</span>
          <AvatarStack :presence={task} />
        </:meta>
        <:actions>
          <Button :to="CellarPage">Cellar</Button>
        </:actions>
      </PageHeader>
      <p :if={task.description != nil}>{task.description}</p>
    </div>
    """
  end
end
