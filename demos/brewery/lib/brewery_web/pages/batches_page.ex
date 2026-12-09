defmodule BreweryWeb.BatchesPage do
  @moduledoc """
  The batches, the newest batch first, 25 to a page: filtered by the
  searches of the filter bar (Brewed between: two dates), with saved
  filters on the server (`FilterPreset`), sorted by the headers, with the columns that
  the user shows. Each links to its batch and its recipe, and has its
  actions (Clone opens New batch with its values); its stage and its brew
  day are edited in place. New batch opens the batch's form; the selected batches move on together.
  The filter editor counts a field's values (`:facets`), the header the
  batches that the filter finds (the read's `count`), and the pages are
  links. On the calendar a batch dragged to another day, and on the
  schedule a bar moved or its end resized, reschedule the batch
  (`schedule`).
  """
  use BreweryWeb.UI, :component
  alias Brewery.Production.{Batch, FilterPreset}
  alias BreweryWeb.{BatchComments, BatchFields, BatchPage, RecipePage, StageProgress}

  component :batches_page do
    route "/batches"
    title("Batches")
    description "Every batch of the brewery, the newest first."
    authorize_with(Batch)

    template ~PYRO"""
    <div>
      <PageHeader title="Batches">
        <:meta>
          <span :if={batches.count != nil} data-part="count">{batches.count} batches</span>
          <AvatarStack :presence={:page} />
        </:meta>
        <:actions>
          <Button :run={create(Batch)} :open="modal" :draft={:recover}
            :form-fragment={BatchFields} variant={:solid} :shortcut="new_batch: N">New batch</Button>
          <IconButton :run={export(batches, :csv)} icon="download" extra_icon="file-csv"
            label="Export CSV" tip variant={:outline} :shortcut="export_csv: E" />
          <IconButton :run={export(batches, :xlsx)} icon="download" extra_icon="file-spreadsheet"
            label="Export Excel" tip variant={:outline} />
        </:actions>
      </PageHeader>
      <FilterBar :as="f" :presets="server FilterPreset" :facets>
        <:search name="by_number" label="Batch number" placeholder="B-1042"
          :where="contains(batch_number, {input})" />
        <:search name="late" label="Late" :where="late? == true" />
        <:search name="brewed" label="Brewed between"
          :where="brew_date >= {input.from} and brew_date <= {input.to}" />
        <:search name="in_progress" label="In progress"
          :where="stage in [:brewing, :fermenting, :conditioning, :packaging]" />
        <:presets><PresetMenu /></:presets>
      </FilterBar>
      <Tabs label="Views" :url="view">
        <Tab value="table">Table</Tab>
        <Tab value="board">Board</Tab>
        <Tab value="calendar">Calendar</Tab>
        <Tab value="schedule">Schedule</Tab>
        <Tab value="timeline">Timeline</Tab>
        <Tab value="by_stage">By stage</Tab>
        <:panel>
          <div :if={view == "table"}>
            <DataTable label="Batches" :as="table" :select :read="
              batches <- Batch.read
                where {f}
                sort {table.sort}, -batch_number
                page {pager}
            " :realtime="create prepend, update replace, destroy remove">
              <:col :field={:batch_number} :let={b} label="Batch" :show="always">
                <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
                <AvatarStack :presence={b} />
              </:col>
              <:col :field={:recipe} :let={b}>
                <Link :to="RecipePage(id: {b.recipe.id})">{b.recipe.name}</Link>
              </:col>
              <:col :field={:stage} :let={b} :edit={update(b)}>
                <StageProgress batch={b} />
              </:col>
              <:col :field={:brew_date} label="Brew day" :edit={schedule(b)} />
              <:col :field={:volume} summary={:sum} />
              <:col :field={:brewer} :show="optional" />
              <:col :field={:notes} :show="optional" />
              <:row_actions :let={b}>
                <Menu label={"Actions for " <> b.batch_number} icon_only size={:sm}>
                  <MenuItem value="start_brewing" icon="flask" :run={start_brewing(b)}
                    :confirm="Start the brew day of this batch today?">Start brewing</MenuItem>
                  <MenuItem value="advance" icon="arrow-right" :run={advance(b)}
                    :confirm="Move the batch to its next stage?">Next stage</MenuItem>
                  <MenuItem value="clone" icon="copy" :run={clone(b)} :open="modal" :draft={:recover}
                    :form-fragment={BatchFields}>Clone</MenuItem>
                  <MenuItem value="comments" icon="message" :to="BatchComments(id: {b.id})"
                    :open="drawer">Comments</MenuItem>
                  <MenuSeparator />
                  <MenuItem value="dump" icon="droplet" danger :run={dump(b)} :open="modal" :draft={:guard}
                    :confirm="Dump the batch? It cannot be packaged after this.">Dump</MenuItem>
                  <MenuItem value="delete" icon="trash" danger :run={destroy(b)}
                    :confirm="Delete the batch? Its quality tests go with it.">Delete</MenuItem>
                </Menu>
              </:row_actions>
            </DataTable>
            <Toolbar label="Selected batches" :if={table.selection.count > 0}>
              <Button :run={bulk(advance, table.selection)}
                :confirm="Move the selected batches to their next stage?">Next stage</Button>
            </Toolbar>
            <Pagination :as="pager" page_size={25} />
          </div>
          <div :if={view == "board"}>
            <KanbanBoard label="Batches by stage" :lanes={:stage} moving_label="Moving"
              :read="board <- Batch.read where {f}"
              :realtime="create append, update replace, destroy remove">
              <:content :let={b}>
                <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
                <span>{b.recipe.name}</span>
                <AvatarStack :presence={b} />
              </:content>
              <:meta :let={b}>
                <span :if={b.brewer != nil}>{b.brewer.name}</span>
              </:meta>
            </KanbanBoard>
          </div>
          <div :if={view == "calendar"}>
            <Calendar label="Brew days" :range={{:brew_date, :package_date}}
              :read="brews <- Batch.read where {f}" :realtime="reload"
              :on-move={run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>
              <:content :let={b}>
                <Link :to="BatchPage(id: {b.id})" :open="modal">{b.batch_number}</Link>
                <AvatarStack :presence={b} />
              </:content>
            </Calendar>
          </div>
          <div :if={view == "schedule"}>
            <Gantt label="Schedule" :range={{:brew_date, :package_date}} :group={:stage}
              :read="planned <- Batch.read where {f}" :realtime="reload"
              :on-move={run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}
              :on-resize={run(schedule(detail(:id)), brew_date: detail(:start), package_date: detail(:end))}>
              <:col id="batch" label="Batch" :let={b}>{b.batch_number} <AvatarStack :presence={b} /></:col>
              <:col id="recipe" label="Recipe" :let={b}>{b.recipe.name}</:col>
            </Gantt>
          </div>
          <div :if={view == "timeline"}>
            <Timeline label="Timeline" orientation={:horizontal} :range={{:brew_date, :package_date}}
              :read="timeline <- Batch.read where {f} sort brew_date" :realtime="reload">
              <:content :let={b}>{b.batch_number} {b.recipe.name} <AvatarStack :presence={b} /></:content>
            </Timeline>
          </div>
          <div :if={view == "by_stage"}>
            <DataTable label="Batches by stage" :group={:stage}
              :read="by_stage <- Batch.read where {f} sort -batch_number page 100" :realtime="reload">
              <:col :field={:batch_number} label="Batch" :let={b}>
                {b.batch_number} <AvatarStack :presence={b} />
              </:col>
              <:col :field={:recipe} />
              <:col :field={:volume} summary={:sum} />
            </DataTable>
          </div>
        </:panel>
      </Tabs>
    </div>
    """
  end
end
