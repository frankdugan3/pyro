# The calendar grids of Expr: the weeks of a month with their event bars
# in lanes, and the timed events of days in columns.

defmodule Pyro.Expr.Functions.MonthWeeks do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :month_weeks,
    args: [
      date: :string,
      starts_on: :integer,
      items: {:list, {:var, :t, {:map, [from: :string, to: :string]}}}
    ],
    returns:
      {:list,
       {:map,
        [
          start: :string,
          days:
            {:list,
             {:map,
              [
                day: :string,
                outside: :boolean,
                weekend: :boolean,
                count: :integer,
                hidden: :integer
              ]}},
          segs:
            {:list,
             {:map,
              [
                item: {:var, :t},
                col: :integer,
                span: :integer,
                lane: :integer,
                before: :boolean,
                after: :boolean
              ]}}
        ]}},
    doc: """
    The weeks of the month of `date`, weeks starting on `starts_on` (1 for
    Monday to 7 for Sunday): each with its `start`, its seven `days` and
    the bars (`segs`) of the items that are on it, from the day `from` to
    the day `to`. A bar is in the first lane (from 0) where no bar before
    it in the week overlaps it; `segs` has the bars of the lanes 0 to 2. A
    day has whether it is `outside` the month or on a `weekend`, the
    `count` of its bars and how many are `hidden` (lane 3 and on). `col`
    and `span` are the bar's first day of the week (from 0) and its days;
    `before` and `after` whether the item goes on before or after the week.
    """

  # February 2027 starts on a Monday and has four weeks.
  examples [
    {["2027-02-10", 1, []],
     for w <- [1, 8, 15, 22] do
       %{
         start: "2027-02-" <> String.pad_leading(Integer.to_string(w), 2, "0"),
         segs: [],
         days:
           for i <- 0..6 do
             day = "2027-02-" <> String.pad_leading(Integer.to_string(w + i), 2, "0")
             %{day: day, outside: false, weekend: i >= 5, count: 0, hidden: 0}
           end
       }
     end},
    {["2027-02-10", 7, [%{from: "2027-02-10", to: "2027-02-10"}]],
     [
       %{start: "2027-01-31", outside: [0]},
       %{start: "2027-02-07", seg: true},
       %{start: "2027-02-14"},
       %{start: "2027-02-21"},
       %{start: "2027-02-28", outside: [1, 2, 3, 4, 5, 6]}
     ]
     |> Enum.map(fn w ->
       start = Date.from_iso8601!(w.start)

       %{
         start: w.start,
         segs:
           if(w[:seg],
             do: [
               %{
                 item: %{from: "2027-02-10", to: "2027-02-10"},
                 col: 3,
                 span: 1,
                 lane: 0,
                 before: false,
                 after: false
               }
             ],
             else: []
           ),
         days:
           for i <- 0..6 do
             day = Date.add(start, i)

             %{
               day: Date.to_iso8601(day),
               outside: i in (w[:outside] || []),
               weekend: Date.day_of_week(day) > 5,
               count: if(w[:seg] && i == 3, do: 1, else: 0),
               hidden: 0
             }
           end
       }
     end)},
    {[
       "2027-02-10",
       1,
       [
         %{from: "2027-01-31", to: "2027-02-02"},
         %{from: "2027-02-02", to: "2027-02-02"},
         %{from: "2027-02-02", to: "2027-02-02"},
         %{from: "2027-02-02", to: "2027-02-02"}
       ]
     ],
     for w <- [1, 8, 15, 22] do
       bars =
         if w == 1,
           do: [
             %{
               item: %{from: "2027-01-31", to: "2027-02-02"},
               col: 0,
               span: 2,
               lane: 0,
               before: true,
               after: false
             },
             %{
               item: %{from: "2027-02-02", to: "2027-02-02"},
               col: 1,
               span: 1,
               lane: 1,
               before: false,
               after: false
             },
             %{
               item: %{from: "2027-02-02", to: "2027-02-02"},
               col: 1,
               span: 1,
               lane: 2,
               before: false,
               after: false
             }
           ],
           else: []

       %{
         start: "2027-02-" <> String.pad_leading(Integer.to_string(w), 2, "0"),
         segs: bars,
         days:
           for i <- 0..6 do
             day = "2027-02-" <> String.pad_leading(Integer.to_string(w + i), 2, "0")
             {count, hidden} = if(w == 1, do: Enum.at([{1, 0}, {4, 1}], i, {0, 0}), else: {0, 0})
             %{day: day, outside: false, weekend: i >= 5, count: count, hidden: hidden}
           end
       }
     end}
  ]

  def elixir(date, starts_on, items) do
    month = date |> Date.from_iso8601!() |> Date.beginning_of_month()
    first = week_start(month, starts_on)
    last = week_start(Date.end_of_month(month), starts_on)

    for w <- 0..div(Date.diff(last, first), 7) do
      week(Date.add(first, w * 7), month, items)
    end
  end

  defp week_start(d, starts_on), do: Date.add(d, -rem(Date.day_of_week(d) - starts_on + 7, 7))

  defp week(start, month, items) do
    stop = Date.add(start, 6)

    segs =
      items
      |> Enum.filter(fn item ->
        not Date.before?(Date.from_iso8601!(item.to), start) and
          not Date.after?(Date.from_iso8601!(item.from), stop)
      end)
      |> Enum.reduce([], fn item, placed -> placed ++ [seg(item, start, placed)] end)

    %{
      start: Date.to_iso8601(start),
      segs: Enum.filter(segs, &(&1.lane < 3)),
      days:
        for i <- 0..6 do
          day = Date.add(start, i)
          on = Enum.filter(segs, &(&1.col <= i and i < &1.col + &1.span))

          %{
            day: Date.to_iso8601(day),
            outside: Date.beginning_of_month(day) != month,
            weekend: Date.day_of_week(day) > 5,
            count: length(on),
            hidden: Enum.count(on, &(&1.lane >= 3))
          }
        end
    }
  end

  defp seg(item, start, placed) do
    from = Date.diff(Date.from_iso8601!(item.from), start)
    to = Date.diff(Date.from_iso8601!(item.to), start)
    col = max(0, from)
    last = min(6, to)

    %{
      item: item,
      col: col,
      span: last - col + 1,
      lane: lane(placed, col, last, 0),
      before: from < 0,
      after: to > 6
    }
  end

  defp lane(placed, col, last, n) do
    if Enum.any?(placed, &(&1.lane == n and &1.col <= last and col <= &1.col + &1.span - 1)),
      do: lane(placed, col, last, n + 1),
      else: n
  end

  def typescript,
    do: ~S"""
    <T extends { from: string; to: string }>(
      date: string,
      startsOn: number,
      items: readonly T[],
    ): {
      start: string;
      days: { day: string; outside: boolean; weekend: boolean; count: number; hidden: number }[];
      segs: { item: T; col: number; span: number; lane: number; before: boolean; after: boolean }[];
    }[] => {
      const DAY = 86400000;
      const utc = (d: string): number => Date.UTC(Number(d.slice(0, 4)), Number(d.slice(5, 7)) - 1, Number(d.slice(8, 10)));
      const iso = (ms: number): string => new Date(ms).toISOString().slice(0, 10);
      const weekday = (ms: number): number => ((new Date(ms).getUTCDay() + 6) % 7) + 1;
      const weekStart = (ms: number): number => ms - ((weekday(ms) - startsOn + 7) % 7) * DAY;
      const month = date.slice(0, 7);
      const monthStart = utc(month + "-01");
      const monthEnd = Date.UTC(Number(date.slice(0, 4)), Number(date.slice(5, 7)), 0);
      const first = weekStart(monthStart);
      const weeks = Math.round((weekStart(monthEnd) - first) / DAY / 7);
      return Array.from({ length: weeks + 1 }, (_, w) => {
        const start = first + w * 7 * DAY;
        const segs: { item: T; col: number; span: number; lane: number; before: boolean; after: boolean }[] = [];
        for (const item of items) {
          const from = Math.round((utc(item.from) - start) / DAY);
          const to = Math.round((utc(item.to) - start) / DAY);
          if (to < 0 || from > 6) continue;
          const col = Math.max(0, from);
          const last = Math.min(6, to);
          let lane = 0;
          while (segs.some((g) => g.lane === lane && g.col <= last && col <= g.col + g.span - 1)) lane += 1;
          segs.push({ item, col, span: last - col + 1, lane, before: from < 0, after: to > 6 });
        }
        return {
          start: iso(start),
          segs: segs.filter((g) => g.lane < 3),
          days: Array.from({ length: 7 }, (_, i) => {
            const day = start + i * DAY;
            const on = segs.filter((g) => g.col <= i && i < g.col + g.span);
            return {
              day: iso(day),
              outside: iso(day).slice(0, 7) !== month,
              weekend: weekday(day) > 5,
              count: on.length,
              hidden: on.filter((g) => g.lane >= 3).length,
            };
          }),
        };
      });
    }
    """
end

defmodule Pyro.Expr.Functions.TimeColumns do
  @moduledoc false
  use Pyro.Expr.Function,
    name: :time_columns,
    args: [
      days: {:list, :string},
      items:
        {:list, {:var, :t, {:map, [from: :string, to: :string, start: :integer, stop: :integer]}}}
    ],
    returns:
      {:list,
       {:map,
        [
          day: :string,
          items:
            {:list,
             {:map,
              [item: {:var, :t}, top: :integer, len: :integer, col: :integer, cols: :integer]}}
        ]}},
    doc: """
    The timed items of each day, in columns where they overlap: the items
    that start (`start`, in minutes from midnight, not below 0) and stop
    (`stop`) on the day (`from` and `to`). An item is at least 30 minutes
    long and ends by midnight; it is in the first column (from 0) where no
    item before it overlaps it, and `cols` is the number of columns of the
    items that it overlaps (itself too).
    """

  examples [
    {[
       ["2026-11-12"],
       [
         %{from: "2026-11-12", to: "2026-11-12", start: 540, stop: 600},
         %{from: "2026-11-12", to: "2026-11-12", start: 570, stop: 580},
         %{from: "2026-11-12", to: "2026-11-12", start: -1, stop: -1},
         %{from: "2026-11-11", to: "2026-11-12", start: 60, stop: 120}
       ]
     ],
     [
       %{
         day: "2026-11-12",
         items: [
           %{
             item: %{from: "2026-11-12", to: "2026-11-12", start: 540, stop: 600},
             top: 540,
             len: 60,
             col: 0,
             cols: 2
           },
           %{
             item: %{from: "2026-11-12", to: "2026-11-12", start: 570, stop: 580},
             top: 570,
             len: 30,
             col: 1,
             cols: 2
           }
         ]
       }
     ]},
    {[["2026-11-12", "2026-11-13"], []],
     [%{day: "2026-11-12", items: []}, %{day: "2026-11-13", items: []}]}
  ]

  def elixir(days, items) do
    for day <- days do
      placed =
        items
        |> Enum.filter(&(&1.start >= 0 and &1.from == day and &1.to == day))
        |> Enum.reduce([], fn item, placed ->
          stop = min(1440, max(item.start + 30, item.stop))
          top = item.start

          placed ++
            [%{item: item, top: top, len: stop - top, col: column(placed, top, stop, 0), cols: 1}]
        end)

      %{day: day, items: Enum.map(placed, &%{&1 | cols: columns(&1, placed)})}
    end
  end

  defp column(placed, top, stop, col) do
    if Enum.any?(placed, &(&1.col == col and &1.top < stop and top < &1.top + &1.len)),
      do: column(placed, top, stop, col + 1),
      else: col
  end

  defp columns(it, placed) do
    placed
    |> Enum.filter(&(&1.top < it.top + it.len and it.top < &1.top + &1.len))
    |> Enum.reduce(1, &max(&2, &1.col + 1))
  end

  def typescript,
    do: ~S"""
    <T extends { from: string; to: string; start: number; stop: number }>(
      days: readonly string[],
      items: readonly T[],
    ): { day: string; items: { item: T; top: number; len: number; col: number; cols: number }[] }[] =>
      days.map((day) => {
        const placed: { item: T; top: number; len: number; col: number; cols: number }[] = [];
        for (const item of items) {
          if (item.start < 0 || item.from !== day || item.to !== day) continue;
          const stop = Math.min(1440, Math.max(item.start + 30, item.stop));
          const top = item.start;
          let col = 0;
          while (placed.some((q) => q.col === col && q.top < stop && top < q.top + q.len)) col += 1;
          placed.push({ item, top, len: stop - top, col, cols: 1 });
        }
        return {
          day,
          items: placed.map((it) => ({
            ...it,
            cols: placed
              .filter((q) => q.top < it.top + it.len && it.top < q.top + q.len)
              .reduce((acc, q) => Math.max(acc, q.col + 1), 1),
          })),
        };
      })
    """
end
