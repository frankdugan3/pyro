defmodule BreweryWeb.CellarPage do
  @moduledoc """
  The work of the cellar: its tasks on a board whose lanes the team keeps
  (`Brewery.Production.CellarStage`, dynamic lanes), on the same board with
  a row for each assignee (swimlanes: a move changes the lane and the
  assignee), and on a calendar by their due day. A task opens as a modal
  (`BreweryWeb.CellarTaskPage`); the cards show who has a task open, and
  who moves one. The team adds, renames, orders and deletes the lanes on
  the board.
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.CellarTask
  alias BreweryWeb.CellarTaskPage

  component :cellar_page do
    route "/cellar"
    title("Cellar")
    description "The tasks of the cellar, by lane and by due day."
    authorize_with(CellarTask)

    template ~PYRO"""
    <div>
      <PageHeader title="Cellar">
        <:meta><AvatarStack :presence={:page} /></:meta>
      </PageHeader>
      <Tabs label="Views" :url="view">
        <Tab value="board">Board</Tab>
        <Tab value="assignees">By assignee</Tab>
        <Tab value="calendar">Calendar</Tab>
        <:panel>
          <div :if={view == "board"}>
            <KanbanBoard label="Cellar tasks" :lanes={:stage} :realtime="reload"
              :read="tasks <- CellarTask.read" moving_label="Moving">
              <:content :let={t}>
                <Link :to="CellarTaskPage(id: {t.id})" :open="modal">{t.title}</Link>
                <AvatarStack :presence={t} />
              </:content>
              <:meta :let={t}>
                <span :if={t.assignee != nil}>{t.assignee.name}</span>
                <span :if={t.due_on != nil}>{t.due_on}</span>
                <Badge :if={t.overdue? == true} variant={:danger}>Overdue</Badge>
              </:meta>
            </KanbanBoard>
          </div>
          <div :if={view == "assignees"}>
            <KanbanBoard label="Cellar tasks by assignee" :lanes={:stage} :rows={:assignee}
              :realtime="reload" :read="tasks_by_assignee <- CellarTask.read" moving_label="Moving">
              <:content :let={t}>
                <Link :to="CellarTaskPage(id: {t.id})" :open="modal">{t.title}</Link>
                <AvatarStack :presence={t} />
              </:content>
              <:meta :let={t}>
                <span :if={t.due_on != nil}>{t.due_on}</span>
                <Badge :if={t.overdue? == true} variant={:danger}>Overdue</Badge>
              </:meta>
            </KanbanBoard>
          </div>
          <div :if={view == "calendar"}>
            <Calendar label="Due days" :range={:due_on} :realtime="reload"
              :read="due <- CellarTask.read">
              <:content :let={t}>
                <Link :to="CellarTaskPage(id: {t.id})" :open="modal">{t.title}</Link>
                <AvatarStack :presence={t} />
              </:content>
            </Calendar>
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
