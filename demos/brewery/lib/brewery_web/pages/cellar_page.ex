defmodule BreweryWeb.CellarPage do
  @moduledoc """
  The work of the cellar: its tasks on a board whose lanes the team keeps
  (`Brewery.Production.CellarStage`, dynamic lanes; each lane and No lane
  reads 20 tasks at a time, with Load more), on the same board with
  a row for each assignee (swimlanes: a move changes the lane and the
  assignee), on a calendar by their due day, and by their hours: the
  schedule (a calendar whose week and day views place a task at its
  time; a drag or Shift and an arrow move it by 15 minutes) and the day
  plan (a Gantt chart by assignee, in the brewery's time zone, whose bars
  move and resize by 15 minutes; its day zoom shows the hours). A move
  runs `schedule`. A task opens as a modal
  (`BreweryWeb.CellarTaskPage`); the cards show who has a task open, and
  who moves one (a card, a lane, a task on the schedule or the day plan)
  and where it would go; nobody else moves it until they drop it. The
  team adds, renames, orders and deletes the lanes on the board.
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
        <Tab value="schedule">Schedule</Tab>
        <Tab value="day_plan">Day plan</Tab>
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
          <div :if={view == "schedule"}>
            <Calendar label="Schedule" :range={{:starts_at, :ends_at}} :realtime="reload"
              :read="hours <- CellarTask.read" moving_label="Moving"
              :on-move={run(schedule(detail(:id)), starts_at: detail(:start), ends_at: detail(:end))}>
              <:content :let={t}>
                <Link :to="CellarTaskPage(id: {t.id})" :open="modal">{t.title}</Link>
                <AvatarStack :presence={t} />
              </:content>
            </Calendar>
          </div>
          <div :if={view == "day_plan"}>
            <Gantt label="Day plan" :range={{:starts_at, :ends_at}} :group={:assignee}
              step={15} time_zone="Europe/Berlin" :realtime="reload" moving_label="Moving"
              :read="plan <- CellarTask.read sort starts_at"
              :on-move={run(schedule(detail(:id)), starts_at: detail(:start), ends_at: detail(:end))}
              :on-resize={run(schedule(detail(:id)), starts_at: detail(:start), ends_at: detail(:end))}>
              <:col id="task" label="Task" :let={t}>
                <Link :to="CellarTaskPage(id: {t.id})" :open="modal">{t.title}</Link>
                <AvatarStack :presence={t} />
              </:col>
              <:col id="tank" label="Tank" :let={t}><span :if={t.tank != nil}>{t.tank.name}</span></:col>
            </Gantt>
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
