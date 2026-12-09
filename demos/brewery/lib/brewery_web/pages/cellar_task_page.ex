defmodule BreweryWeb.CellarTaskPage do
  @moduledoc """
  A task of the cellar: its priority, its lane, its assignee and its due
  day, with the other users who have it open. It follows the task's
  changes (`:pm-realtime` on the `:pm-get`): a move on the board or an edit by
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
    <div :pm-get="task <- CellarTask.read where id == {param(:id)}" :pm-realtime="update replace, destroy remove">
      <PageHeader title={task.title}>
        <:meta>
          <Badge>{pm_text(task.priority)}</Badge>
          <span :if={task.stage != nil} data-part="stage">{task.stage.name}</span>
          <span :if={task.assignee != nil} data-part="assignee">{task.assignee.name}</span>
          <span :if={task.due_on != nil} data-part="due">{task.due_on}</span>
          <span :if={task.starts_at != nil} data-part="starts">{pm_text(task.starts_at)}</span>
          <span :if={task.ends_at != nil} data-part="ends">{pm_text(task.ends_at)}</span>
          <AvatarStack :pm-presence={task} />
        </:meta>
        <:actions>
          <Button :pm-to="CellarPage">Cellar</Button>
        </:actions>
      </PageHeader>
      <p :if={task.description != nil}>{task.description}</p>
    </div>
    """
  end
end
