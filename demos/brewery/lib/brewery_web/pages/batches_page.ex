defmodule BreweryWeb.BatchesPage do
  @moduledoc """
  The batches, the newest batch first, 25 to a page: filtered by the
  searches of the filter bar (Brewed between: two dates), with saved
  filters on the server (`FilterPreset`), sorted by the headers, with the columns that
  the user shows. Each links to its batch and its recipe, and has its
  actions (Clone opens New batch with its values); its stage and its brew
  day are edited in place. New batch opens the batch's form; the selected batches move on together.
  The filter editor counts a field's values (`:pm-search-counts`), the header the
  batches that the filter finds (the read's `count`), and the pages are
  links. On the calendar a batch dragged to another day, and on the
  schedule a bar moved or its end resized, reschedule the batch
  (`schedule`).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, FilterPreset}
  alias BreweryWeb.{BatchComments, BatchFields, BatchPage, RecipePage, StageProgress}

  component :batches_page do
    route("/batches")
    title("Batches")
    description("Every batch of the brewery, the newest first.")
    authorize_with(Batch)

    template(~PYRO"""
    <div>
      <PageHeader title="Batches">
        <:meta>
          <span :if={batches.count != nil} data-part="count">{batches.count} batches</span>
          <AvatarStack :pm-presence={:page} />
        </:meta>
        <:actions>
          <Button :pm-run={create(Batch)} :pm-open-in="modal" :pm-draft="recover"
            :pm-run-form={BatchFields} variant={:solid} :shortcut="new_batch: N">New batch</Button>
          <IconButton :pm-run={export(batches, :csv)} icon="download" extra_icon="file-csv"
            label="Export CSV" tip variant={:outline} :shortcut="export_csv: E" />
          <IconButton :pm-run={export(batches, :xlsx)} icon="download" extra_icon="file-spreadsheet"
            label="Export Excel" tip variant={:outline} />
        </:actions>
      </PageHeader>
      <FilterBar :pm-bind="f" :pm-saved-filters={{:server, FilterPreset}} :pm-search-counts>
        <:search name="by_number" label="Batch number" placeholder="B-1042"
          :pm-where="contains(batch_number, {input})" />
        <:search name="late" label="Late" :pm-where="late? == true" />
        <:search name="brewed" label="Brewed between"
          :pm-where="brew_date >= {input.from} and brew_date <= {input.to}" />
        <:search name="in_progress" label="In progress"
          :pm-where="stage in [:brewing, :fermenting, :conditioning, :packaging]" />
        <:presets><PresetMenu /></:presets>
      </FilterBar>
      <Tabs label="Views" :pm-bind="view">
        <Tab value="table">Table</Tab>
        <Tab value="board">Board</Tab>
        <Tab value="calendar">Calendar</Tab>
        <Tab value="schedule">Schedule</Tab>
        <Tab value="timeline">Timeline</Tab>
        <Tab value="by_stage">By stage</Tab>
        <:panel>
          <div :if={view == "table"}>
            <DataTable label="Batches" :pm-bind="table" :pm-selectable :pm-read="
              batches <- Batch.read
                where {f}
                sort {table.sort}, -batch_number
                page {pager}
            " :pm-realtime="create prepend, update replace, destroy remove">
              <:col :pm-column={:batch_number} :let={b} label="Batch" :pm-visibility="always">
                <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
                <AvatarStack :pm-presence={b} />
              </:col>
              <:col :pm-column={:recipe} :let={b}>
                <Link :pm-to="RecipePage(id: {b.recipe.id})">{b.recipe.name}</Link>
              </:col>
              <:col :pm-column={:stage} :let={b} :pm-inline-edit={update(b)}>
                <StageProgress batch={b} />
              </:col>
              <:col :pm-column={:brew_date} label="Brew day" :pm-inline-edit={schedule(b)} />
              <:col :pm-column={:volume} summary={:sum} />
              <:col :pm-column={:brewer} :pm-visibility="optional" />
              <:col :pm-column={:notes} :pm-visibility="optional" />
              <:row_actions :let={b}>
                <Menu label={"Actions for " <> b.batch_number} icon_only size={:sm}>
                  <MenuItem value="start_brewing" icon="flask" :pm-run={start_brewing(b)}
                    :pm-confirm="Start the brew day of this batch today?">Start brewing</MenuItem>
                  <MenuItem value="advance" icon="arrow-right" :pm-run={advance(b)}
                    :pm-confirm="Move the batch to its next stage?">Next stage</MenuItem>
                  <MenuItem value="clone" icon="copy" :pm-run={clone(b)} :pm-open-in="modal" :pm-draft="recover"
                    :pm-run-form={BatchFields}>Clone</MenuItem>
                  <MenuItem value="comments" icon="message" :pm-to="BatchComments(id: {b.id})"
                    :pm-open-in="drawer">Comments</MenuItem>
                  <MenuSeparator />
                  <MenuItem value="dump" icon="droplet" danger :pm-run={dump(b)} :pm-open-in="modal" :pm-draft="guard"
                    :pm-confirm="Dump the batch? It cannot be packaged after this.">Dump</MenuItem>
                  <MenuItem value="delete" icon="trash" danger :pm-run={destroy(b)}
                    :pm-confirm="Delete the batch? Its quality tests go with it.">Delete</MenuItem>
                </Menu>
              </:row_actions>
            </DataTable>
            <Toolbar label="Selected batches" :if={table.selection.count > 0}>
              <Button :pm-run={bulk(advance, table.selection)}
                :pm-confirm="Move the selected batches to their next stage?">Next stage</Button>
            </Toolbar>
            <Pagination :pm-bind="pager" page_size={25} />
          </div>
          <div :if={view == "board"}>
            <KanbanBoard label="Batches by stage" :pm-lanes={:stage} moving_label="Moving"
              :pm-read="board <- Batch.read where {f}"
              :pm-realtime="create append, update replace, destroy remove">
              <:content :let={b}>
                <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
                <span>{b.recipe.name}</span>
                <AvatarStack :pm-presence={b} />
              </:content>
              <:meta :let={b}>
                <span :if={b.brewer != nil}>{b.brewer.name}</span>
              </:meta>
            </KanbanBoard>
          </div>
          <div :if={view == "calendar"}>
            <Calendar label="Brew days" :pm-visible-range={{:brew_date, :package_date}}
              :pm-read="brews <- Batch.read where {f}" :pm-realtime="reload"
              :on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>
              <:content :let={b}>
                <Link :pm-to="BatchPage(id: {b.id})" :pm-open-in="modal">{b.batch_number}</Link>
                <AvatarStack :pm-presence={b} />
              </:content>
            </Calendar>
          </div>
          <div :if={view == "schedule"}>
            <Gantt label="Schedule" :pm-visible-range={{:brew_date, :package_date}} :pm-group={:stage}
              :pm-read="planned <- Batch.read where {f}" :pm-realtime="reload"
              :on-move={pm_run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}
              :on-resize={pm_run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>
              <:col id="batch" label="Batch" :let={b}>{b.batch_number} <AvatarStack :pm-presence={b} /></:col>
              <:col id="recipe" label="Recipe" :let={b}>{b.recipe.name}</:col>
            </Gantt>
          </div>
          <div :if={view == "timeline"}>
            <Timeline label="Timeline" orientation={:horizontal} :pm-visible-range={{:brew_date, :package_date}}
              :pm-read="timeline <- Batch.read where {f} sort brew_date" :pm-realtime="reload">
              <:content :let={b}>{b.batch_number} {b.recipe.name} <AvatarStack :pm-presence={b} /></:content>
            </Timeline>
          </div>
          <div :if={view == "by_stage"}>
            <DataTable label="Batches by stage" :pm-group={:stage}
              :pm-read="by_stage <- Batch.read where {f} sort -batch_number page 100" :pm-realtime="reload">
              <:col :pm-column={:batch_number} label="Batch" :let={b}>
                {b.batch_number} <AvatarStack :pm-presence={b} />
              </:col>
              <:col :pm-column={:recipe} />
              <:col :pm-column={:volume} summary={:sum} />
            </DataTable>
          </div>
        </:panel>
      </Tabs>
    </div>
    """)
  end
end
