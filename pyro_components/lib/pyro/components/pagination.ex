defmodule Pyro.Components.Pagination do
  @moduledoc "The pages of a list: the info, Previous and Next, and the numbered pages."
  use Pyro.Component, design: "design.json"

  component :pagination do
    propagate [:color, :font_size]

    description "The pages of a list: the info, Previous and Next, and the numbered pages."

    guide """
    Set `info` to the range that the list shows, such as "1–25 of 112", and
    `has_previous` and `has_next` for the buttons. With `page` and
    `page_count`, the numbered pages show: the first, the last, and the
    pages around the current one, with gaps. A numbered page sends `page`
    with its number; the current page is marked with `aria-current`. With
    `load_more`, one Load more button that sends `next` replaces the page
    controls. Set `page_sizes` to offer a choice of `page_size`; choosing
    one sends `page_size` with the size.

    With `page`, Previous is enabled after the first page; with
    `page_count` too, Next is enabled before the last page, so a caller
    that keeps the page and the count needs neither `has_previous` nor
    `has_next`.
    """

    prop :info, :string,
      text?: true,
      doc: "The range that the list shows, such as \"1–25 of 112\"."

    prop :page, :integer, doc: "The current page, from 1."
    prop :page_count, :integer, doc: "The number of pages, when it is known."

    prop :has_previous, :boolean,
      default: false,
      doc: "When true, there is a page before this one."

    prop :has_next, :boolean, default: false, doc: "When true, there is a page after this one."

    prop :load_more, :boolean,
      default: false,
      reflect?: true,
      doc: "When true, one Load more button replaces the page controls."

    prop :page_size, :integer, default: 25, doc: "The number of rows on a page."

    prop :page_sizes, {:list, :integer},
      default: [],
      doc: "The page sizes to choose from. With fewer than two, there is no choice."

    event :previous, doc: "The user asked for the page before."
    event :next, doc: "The user asked for the page after, or for more rows."
    event :page, detail: [page: :integer], doc: "The user chose a numbered page."
    event :page_size, detail: [size: :integer], doc: "The user chose a page size."

    messages do
      message :nav, "Pagination", doc: "The accessible name of the navigation."
      message :previous, "Previous page", doc: "The accessible name of the Previous button."
      message :next, "Next page", doc: "The accessible name of the Next button."
      message :load_more, "Load more", doc: "The text of the Load more button."
      message :page_size, "Per page", doc: "The label of the page size choice."
      message :page, "Page {$page :integer}", doc: "The accessible name of a numbered page."

      message :page_of, "Page {$page :integer} of {$count :integer}",
        doc: "The current page and the number of pages, on a narrow screen."
    end

    # The list of pages is the first page, a gap, the pages around the
    # current one, a gap and the last page; an entry is a page, or 0 for a
    # gap.
    helper :entries do
      arg :page, :integer
      arg :count, :integer
      returns :integer
      doc "The number of entries of the list: pages and gaps."
      examples [{[1, 1], 1}, {[1, 2], 2}, {[1, 5], 4}, {[5, 13], 7}, {[13, 13], 4}]

      body do
        if count <= 1,
          do: 1,
          else:
            2 + max(0, window_to(page, count) - window_from(page) + 1) +
              gaps(window_from(page), window_to(page, count), count)
      end
    end

    helper :has_choice do
      arg :sizes, {:list, :integer}
      returns :boolean
      doc "Whether there is a choice of page sizes: two or more."
      examples [{[[]], false}, {[[25]], false}, {[[10, 25]], true}]
      body do: Enum.count(sizes) > 1
    end

    # The pages around the current one, from `window_from` to `window_to`.
    helper :window_from do
      arg :page, :integer
      returns :integer
      private? true
      body do: max(2, page - 1)
    end

    helper :window_to do
      arg :page, :integer
      arg :count, :integer
      returns :integer
      private? true
      body do: min(count - 1, page + 1)
    end

    helper :gaps do
      arg :from, :integer
      arg :to, :integer
      arg :count, :integer
      returns :integer
      private? true
      body do: if(from > 2, do: 1, else: 0) + if(to < count - 1, do: 1, else: 0)
    end

    helper :entry do
      arg :index, :integer
      arg :page, :integer
      arg :count, :integer
      returns :integer
      doc "The page of an entry of the list, from 0, or 0 for a gap."

      examples [
        {[0, 5, 13], 1},
        {[1, 5, 13], 0},
        {[2, 5, 13], 4},
        {[4, 5, 13], 6},
        {[5, 5, 13], 0},
        {[6, 5, 13], 13},
        {[1, 1, 2], 2},
        {[2, 1, 5], 0}
      ]

      body do
        if index == 0,
          do: 1,
          else:
            entry_after(
              index - 1 - if(window_from(page) > 2, do: 1, else: 0),
              window_from(page),
              window_to(page, count),
              count
            )
      end
    end

    # The entry `k` after the first page and its gap: a page of the
    # window, the gap after it, or the last page.
    helper :entry_after do
      arg :k, :integer
      arg :from, :integer
      arg :to, :integer
      arg :count, :integer
      returns :integer
      private? true

      body do
        if k < 0,
          do: 0,
          else:
            if(k < max(0, to - from + 1),
              do: from + k,
              else: if(k == max(0, to - from + 1) and to < count - 1, do: 0, else: count)
            )
      end
    end

    announce :info

    list_value :page,
      prop: :page,
      size: :page_size,
      total: :page_count,
      event: :page,
      events: [:previous, :next, :page_size],
      doc: "The page."

    template ~PYRO"""
    <nav aria-label={msg(:nav)}>
      <p :if={info != nil} :part="info">{info}</p>
      <Pyro.Components.Button
        :if={load_more and has_next}
        :part="more"
        icon="chevron-down"
        variant={:outline}
        label={msg(:load_more)}
        :on-click={emit(:next)}
      />
      <div :if={not load_more} :part="pages">
        <Pyro.Components.IconButton
          :part="previous"
          icon="chevron-left"
          label={msg(:previous)}
          disabled={not (has_previous or (page != nil and page > 1))}
          :on-click={emit(:previous)}
        />
        <ul :if={page != nil and page_count != nil and page_count > 1} :part="list">
          <li :for={i <- 0..(entries(page, page_count) - 1)} :part="entry">
            <button
              :if={entry(i, page, page_count) > 0}
              type="button"
              :part="page"
              :concept={control(:ghost, nil, :sm)}
              aria-current={if entry(i, page, page_count) == page, do: "page", else: nil}
              aria-label={msg(:page, page: entry(i, page, page_count))}
              :on-click={emit(:page, page: entry(i, page, page_count))}
            >
              {Integer.to_string(entry(i, page, page_count))}
            </button>
            <span :else :part="gap" aria-hidden="true">…</span>
          </li>
        </ul>
        <span :if={page != nil and page_count != nil and page_count > 1} :part="compact">
          {msg(:page_of, page: page, count: page_count)}
        </span>
        <span :if={page != nil and (page_count == nil or page_count <= 1)} :part="current">
          {msg(:page, page: page)}
        </span>
        <Pyro.Components.IconButton
          :part="next"
          icon="chevron-right"
          label={msg(:next)}
          disabled={not (has_next or (page != nil and page_count != nil and page < page_count))}
          :on-click={emit(:next)}
        />
      </div>
      <div :if={has_choice(page_sizes)} :part="size">
        <label :part="size_label" for={id_of(:size_select)}>{msg(:page_size)}</label>
        <select
          :part="size_select"
          id={id_of(:size_select)}
          :concept={field(:standard, nil, :sm)}
          :on-change={emit(:page_size, size: String.to_integer(target_value()))}
        >
          <option
            :for={size <- page_sizes}
            value={Integer.to_string(size)}
            selected={size == page_size}
          >
            {Integer.to_string(size)}
          </option>
        </select>
      </div>
    </nav>
    """

    style ~CSS"""
    :host {
      display: flex;
      flex-wrap: wrap;
      gap: --space(3) --space(6);
      align-items: center;
      justify-content: space-between;
      padding-block: --space(3);
      color: --color(neutral, contrast_muted);
      font-size: --font-size(small);
    }

    :host([data-load-more]) {
      justify-content: center;
    }

    [part~="info"] {
      margin: 0;
      font-variant-numeric: tabular-nums;
    }

    :host([data-load-more]) [part~="info"] {
      flex-basis: 100%;
      text-align: center;
    }

    [part~="pages"], [part~="list"] {
      display: flex;
      gap: --space(1);
      align-items: center;
    }

    [part~="list"] {
      margin: 0;
      padding: 0;
      list-style: none;
    }

    /* A page button is at least as wide as it is high. */
    [part~="entry"] {
      display: grid;
      grid-template-columns: minmax(--size(control_sm), auto);
    }

    [part~="page"] {
      font-variant-numeric: tabular-nums;
      font-weight: --font-weight(medium);
    }

    /* The concept has no current state, so the current page has a ring. */
    [part~="page"]:is([aria-current="page"]) {
      box-shadow: inset 0 0 0 --border-width(strong) --color(primary, accent);
      font-weight: --font-weight(heading);
    }

    [part~="gap"] {
      display: inline-flex;
      justify-content: center;
      color: --color(neutral, contrast_muted);
    }

    [part~="current"], [part~="compact"] {
      padding-inline: --space(2);
      color: --color(neutral, contrast);
      font-variant-numeric: tabular-nums;
    }

    [part~="compact"] {
      display: none;
    }

    /* A flex row, so the space between the label and the select is the gap. */
    [part~="size"] {
      display: flex;
      gap: --space(2);
      align-items: center;
    }

    [part~="size-select"] {
      font-family: inherit;
    }

    @media (max-width: 40rem) {
      :host {
        justify-content: center;
      }

      [part~="info"] {
        flex-basis: 100%;
        text-align: center;
      }

      [part~="list"] {
        display: none;
      }

      [part~="compact"] {
        display: inline;
      }
    }
    """

    stories do
      story :default do
        props info: "101–125 of 312",
              page: 5,
              page_count: 13,
              has_previous: true,
              has_next: true,
              page_sizes: [10, 25, 50]

        handles [:page, :previous, :next, :page_size]
        text :size_label, "Per page"
        root tag: :nav, attrs: [aria_label: "Pagination"]
        text :info, "101–125 of 312"
        part :list
        part :gap
        text :compact, "Page 5 of 13"
      end

      story :first do
        props info: "1–25 of 112", page: 1, page_count: 5, has_next: true
        handles [:page, :next]
        part :gap
      end

      story :unknown_count do
        props info: "51–75", page: 3, has_previous: true, has_next: true
        no_part :list
        text :current, "Page 3"
      end

      # The caller keeps the page and the count: no info, and Previous and
      # Next follow the page.
      story :page_and_count do
        props page: 2, page_count: 3
        handles [:page, :previous, :next]
        no_part :info
        part :list
      end

      story :load_more do
        props info: "25 of 112", load_more: true, has_next: true
        handles [:next]
        part :more
        no_part :pages
      end

      story :german do
        props info: "26–50 von 312", page: 2, page_count: 13, has_previous: true, has_next: true
        locale "de"
        root attrs: [aria_label: "Seitennavigation"]
        text :compact, "Seite 2 von 13"
      end
    end
  end
end
