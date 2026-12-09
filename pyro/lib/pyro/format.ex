defmodule Pyro.Format do
  @moduledoc """
  `format(value, kind, options)`: one typed expression for the localized
  display of a value, with a closed set of kinds and options that
  `Pyro.Template.Types` checks at compile time.

      format(@batch.brewed_at, :datetime, date: :medium, time: :short)
      format(@batch.volume, :unit, unit: :liter, display: :short)
      format(@invoice.total, :currency, currency: @invoice.currency)
      format(@ratio, :number, style: :percent, max_fraction: 1)
      format(@updated_at, :relative, live: true)
      format(@tags, :list, type: :conjunction)
      format(@size, :bytes)
      format({@from, @to}, :date_range)

  Each target formats at run time, in the locale and the time zone of the
  page: LiveView through `localize` and `tz` in the generated
  `<Lib>.Live.Format` (`live_module/2`), Solid through cached `Intl`
  formatters per locale, zone and options in the generated `format.ts`
  (`ts/1`). No CLDR table is generated. The two may differ where their
  CLDR versions do; the stories hold the texts that both give. In a date
  or a time both write a plain space where CLDR has a narrow no-break
  space or a thin space, as Chromium does, so the text is the same in
  every engine.

  A date, a time or a date-time takes a style, fields (`month: :short,
  day: :numeric`), or `skeleton:`, the fields as a CLDR skeleton string
  that may come from a prop (`"yMMMd"`, `"EEEEjm"`): `y` the year (`yy`
  two digits), `M` the month (`M`, `MM`, `MMM`, `MMMM`, `MMMMM`), `E` the
  weekday (`E`, `EEEE`, `EEEEE`), `d` the day, `j` (or `H`, `h`) the hour
  in the page's hour cycle, `m` the minute and `s` the second; other
  letters are ignored. The locale orders the fields and adds the
  separators, as `Intl` does.

  A date, a time or a date-time is an ISO 8601 string (an instant with an
  offset, such as `"2026-11-22T08:30:00Z"`, is shown in the page's zone; a
  date or a naive date-time as written); LiveView also takes `Date`,
  `Time`, `NaiveDateTime` and `DateTime` values. `zone: :keep` shows an
  instant in its own offset, for a value that the server already shifted.
  A value that does not parse gives `""`. A string is never formatted
  otherwise: text that the server localized is a `:string` prop, shown as
  given.

  In a template, a date, a time or a date-time in text renders inside
  `<time datetime="...">`, with the value as given.

  `local_day(at, zone)` and `local_minutes(at, zone)` stay for layout (the
  day and the minutes of an instant in a zone; a nil zone is the page's),
  and `local_zone()` is the zone of the page.
  """

  alias Pyro.Template.Lower

  @styles ~w(full long medium short)a
  @widths ~w(long short narrow)a
  @digits ~w(numeric two_digit)a
  @fraction {:integer, 0..20}

  @date_fields [
    weekday: @widths,
    year: @digits,
    month: @digits ++ @widths,
    day: @digits
  ]

  @time_fields [hour: @digits, minute: @digits, second: @digits]

  @units ~w(percent byte kilobyte megabyte gigabyte terabyte bit kilobit megabit gigabit
            millimeter centimeter meter kilometer inch foot yard mile
            milliliter liter gallon fluid_ounce gram kilogram ounce pound stone
            acre hectare celsius fahrenheit degree
            millisecond second minute hour day week month year)a

  @kinds %{
    date: %{
      values: [[:string]],
      options: [style: @styles, zone: [:keep], skeleton: :string] ++ @date_fields
    },
    time: %{
      values: [[:string, :integer]],
      options: [style: @styles, zone: [:keep], skeleton: :string] ++ @time_fields
    },
    datetime: %{
      values: [[:string]],
      options:
        [date: @styles, time: @styles, zone: [:keep], skeleton: :string] ++
          @date_fields ++ @time_fields
    },
    date_range: %{values: [[:string], [:string]], options: [style: @styles] ++ @date_fields},
    number: %{
      values: [[:integer, :float, :decimal]],
      options: [
        style: [:decimal, :percent],
        notation: [:standard, :compact],
        min_fraction: @fraction,
        max_fraction: @fraction
      ]
    },
    currency: %{
      values: [[:integer, :float, :decimal]],
      required: [:currency],
      options: [
        currency: :string,
        display: [:symbol, :narrow_symbol, :code, :name],
        min_fraction: @fraction,
        max_fraction: @fraction
      ]
    },
    unit: %{
      values: [[:integer, :float, :decimal]],
      required: [:unit],
      options: [
        unit: @units,
        display: @widths,
        min_fraction: @fraction,
        max_fraction: @fraction
      ]
    },
    relative: %{
      values: [[:string]],
      options: [live: :boolean, numeric: [:auto, :always], style: @widths]
    },
    list: %{
      values: [[{:list, :string}]],
      options: [type: [:conjunction, :disjunction, :unit], style: @widths]
    },
    bytes: %{values: [[:integer]], options: []}
  }

  @doc "The kinds of `format/3`."
  def kinds, do: @kinds |> Map.keys() |> Enum.sort()

  @doc """
  The spec of a kind: `values` (the accepted types of each value),
  `options` (each option and its literal values, `:boolean`, an integer
  range or `:string` for an expression) and `required`.
  """
  def spec(kind), do: Map.fetch(@kinds, kind)

  @doc "The fields that a date, a time or a date-time may name instead of a style."
  def date_fields, do: Keyword.keys(@date_fields)
  def time_fields, do: Keyword.keys(@time_fields)

  @doc "The kinds that render inside `<time datetime>`."
  def time_kinds, do: [:date, :time, :datetime, :relative]

  @doc """
  True when a component of the library calls `format/3` or a zone
  function, or has a `zoned` input, which reads the page's zone.
  """
  def used?(%Pyro.IR.Library{components: components}),
    do: Enum.any?(components, &(uses?(&1) or &1.zoned != nil))

  @doc """
  True when a component calls `format/3`, `local_day/2`, `local_minutes/2`
  or `local_zone/0`, or its controller gets the page's formats (`format:
  true`).
  """
  def uses?(%Pyro.IR.Component{} = c),
    do:
      controller_format?(c) or
        Enum.any?(
          [:format, :local_day, :local_minutes, :local_zone],
          &(Lower.find({c.template, c.fragments}, &1) != nil)
        )

  @doc "True when the component's controller gets the page's formats (`format: true`)."
  def controller_format?(%Pyro.IR.Component{controller: %{format?: true}}), do: true
  def controller_format?(_), do: false

  @doc "True when a component shows a relative time that follows the clock (`live: true`)."
  def live?(%Pyro.IR.Component{} = c) do
    {c.template, c.fragments}
    |> Lower.find_all(:format)
    |> Enum.any?(fn {:format, _, kind, _, opts} -> kind == :relative and opts[:live] == true end)
  end

  @doc """
  The reference algorithm of a relative time, shared by both runtimes: the
  difference in seconds as a count of the largest unit it reaches, rounded
  half away from zero.

      iex> Pyro.Format.relative_unit(-180)
      {-3, :minute}
      iex> Pyro.Format.relative_unit(86_400 * 3)
      {3, :day}
  """
  def relative_unit(seconds) do
    a = abs(seconds)

    {size, unit} =
      cond do
        a < 60 -> {1, :second}
        a < 3600 -> {60, :minute}
        a < 86_400 -> {3600, :hour}
        a < 86_400 * 7 -> {86_400, :day}
        a < 86_400 * 30 -> {86_400 * 7, :week}
        a < 86_400 * 365 -> {2_629_800, :month}
        true -> {31_557_600, :year}
      end

    {round(seconds / size), unit}
  end

  @doc """
  The text of `size` bytes, the reference of both runtimes: `"512 B"`, one
  decimal under 10 of a unit (`"1.2 KB"`), a whole number above (`"34
  MB"`). A unit is 1024 of the one before, up to TB.

      iex> Pyro.Format.bytes_parts(512)
      {:integer, 512, "B"}
      iex> Pyro.Format.bytes_parts(1250)
      {:tenths, 12, "KB"}
  """
  def bytes_parts(size) when size < 1024, do: {:integer, size, "B"}
  def bytes_parts(size), do: bytes_parts(size, 1)

  defp bytes_parts(size, unit) do
    base = Integer.pow(1024, unit)

    if unit < 4 and div(size + div(base, 2), base) >= 1024 do
      bytes_parts(size, unit + 1)
    else
      tenths = div(size * 10 + div(base, 2), base)
      name = Enum.at(~w(B KB MB GB TB), unit)

      if tenths < 100,
        do: {:tenths, tenths, name},
        else: {:integer, div(size + div(base, 2), base), name}
    end
  end

  # LiveView ------------------------------------------------------------------------

  @doc """
  The source of `<Lib>.Live.Format`: the run time of `format/3` and the
  zone functions, through `localize` and `tz`, in the locale and the zone
  of `<Lib>.Live.Locale`.
  """
  def live_module(module, locale_module) do
    ~S'''
    # Generated by Pyro. Do not edit.
    defmodule __FORMAT__ do
      @moduledoc """
      The formats of the components (`format/3` in their templates), in the
      locale and the time zone of the page (`__LOCALE__`), through
      `localize` and `tz`.

      A date, a time or a date-time is an ISO 8601 string or a `Date`,
      `Time`, `NaiveDateTime` or `DateTime`. An instant (with an offset) is
      shown in the page's zone, or in its own with `zone: :keep`; a date or a
      naive date-time as written. A value that does not parse gives `""`. A
      locale that `localize` does not have falls back to `"en"`.
      """

      alias __LOCALE__

      @doc "A date, such as `date(\"2026-11-12\", month: :long, year: :numeric)` or `style: :medium`."
      def date(value, options \\ []) do
        options = with_skeleton(options)

        case local(value, options) do
          nil -> ""
          %Time{} -> ""
          at -> run_dt(&Localize.Date.to_string(to_date(at), format: date_format(options), locale: &1))
        end
      end

      @doc "A time: minutes since midnight, an ISO time or a date-time."
      def time(value, options \\ []) do
        options = with_skeleton(options)

        case wall_time(value, options) do
          nil -> ""
          t -> run_dt(&Localize.Time.to_string(t, format: time_format(options, :short), locale: &1))
        end
      end

      @doc "A date and a time: `date:` and `time:` styles, or fields."
      def datetime(value, options \\ []) do
        options = with_skeleton(options)

        case local(value, options) do
          %Date{} = d ->
            datetime(NaiveDateTime.new!(d, ~T[00:00:00]), options)

          %Time{} ->
            ""

          nil ->
            ""

          at ->
            if fields?(options),
              do: run_dt(&Localize.DateTime.to_string(at, format: {:skeleton, skeleton(options)}, locale: &1)),
              else:
                run_dt(
                  &Localize.DateTime.to_string(at,
                    date_format: Keyword.get(options, :date, :medium),
                    time_format: Keyword.get(options, :time, :short),
                    locale: &1
                  )
                )
        end
      end

      @doc "A range of two days."
      def date_range(from, to, options \\ []) do
        with %Date{} = a <- day(from), %Date{} = b <- day(to) do
          if a == b,
            do: date(a, options),
            else: run_dt(&Localize.Interval.to_string(a, b, format: date_format(options), locale: &1))
        else
          _ -> ""
        end
      end

      @doc """
      A number: `style: :percent`, `notation: :compact`, `min_fraction:`,
      `max_fraction:`. A number, a `Decimal` or a decimal's string.
      """
      def number(value, options \\ []) do
        format =
          cond do
            options[:style] == :percent -> :percent
            options[:notation] == :compact -> :short
            true -> :standard
          end

        with_amount(value, fn amount ->
          run(&Localize.Number.to_string(amount, [format: format, locale: &1] ++ fractions(options)))
        end)
      end

      @doc "An amount of `currency:` (an ISO 4217 code), shown as a `display:`."
      def currency(value, options), do: with_amount(value, &currency_text(&1, options))

      defp currency_text(value, options) do
        {format, symbol} =
          case Keyword.get(options, :display, :symbol) do
            :name -> {:currency_long, :standard}
            :code -> {:currency, :iso}
            :narrow_symbol -> {:currency, :narrow}
            :symbol -> {:currency, :standard}
          end

        run(
          &Localize.Number.to_string(
            value,
            [
              format: format,
              currency: options[:currency],
              currency_symbol: symbol,
              locale: &1
            ] ++ fractions(options)
          )
        )
      end

      @doc "A measure of `unit:`, shown `display: :short` (the default), `:long` or `:narrow`."
      def unit(value, options), do: with_amount(value, &unit_text(&1, options))

      defp unit_text(value, options) do
        case Localize.Unit.new(value, options |> Keyword.fetch!(:unit) |> Atom.to_string() |> String.replace("_", "-")) do
          {:ok, unit} -> run(&Localize.Unit.to_string(unit, format: Keyword.get(options, :display, :short), locale: &1))
          _ -> ""
        end
      end

      # A number or a `Decimal` as it is, and a decimal's string (as JSON
      # has it) as a `Decimal`; `""` for anything else.
      defp with_amount(value, fun) when is_number(value), do: fun.(value)
      defp with_amount(%Decimal{} = value, fun), do: fun.(value)

      defp with_amount(value, fun) when is_binary(value) do
        case Decimal.parse(value) do
          {%Decimal{} = d, ""} -> fun.(d)
          _ -> ""
        end
      end

      defp with_amount(_value, _fun), do: ""

      @doc "The time from now to an instant: \"3 minutes ago\", \"in 2 days\"."
      def relative(value, options \\ []) do
        case instant(value) do
          %DateTime{} = at ->
            {n, unit} = relative_unit(DateTime.diff(at, DateTime.utc_now(), :millisecond) / 1000)

            style =
              case Keyword.get(options, :style, :long) do
                :long -> :standard
                other -> other
              end

            run(
              &Localize.DateTime.Relative.to_string(n,
                unit: unit,
                numeric: Keyword.get(options, :numeric, :auto),
                format: style,
                locale: &1
              )
            )

          _ ->
            ""
        end
      end

      @doc "A list of strings: `type: :conjunction` (the default), `:disjunction` or `:unit`."
      def list(items, options \\ []) when is_list(items) do
        type =
          case Keyword.get(options, :type, :conjunction) do
            :conjunction -> "standard"
            :disjunction -> "or"
            :unit -> "unit"
          end

        style =
          case Keyword.get(options, :style, :long) do
            :long -> type
            width -> "#{type}_#{width}"
          end

        run(&Localize.List.to_string(items, list_style: String.to_existing_atom(style), locale: &1))
      end

      @doc "A size in bytes: \"512 B\", \"1.2 KB\" (one decimal under 10), \"34 MB\"."
      def bytes(size) when is_integer(size) do
        {kind, n, name} = bytes_parts(size)

        case kind do
          :integer -> "#{n} #{name}"
          :tenths -> run(&Localize.Number.to_string(n / 10, fractional_digits: 1, locale: &1)) <> " " <> name
        end
      end

      @doc "The day of `at` (an ISO date or date-time) in `zone` (nil: the page's), or \"\"."
      def local_day(at, zone) do
        case local(at, zone: zone || Locale.time_zone()) do
          %Date{} = d -> Date.to_iso8601(d)
          %Time{} -> ""
          nil -> ""
          n -> n |> to_date() |> Date.to_iso8601()
        end
      end

      @doc "The minutes since midnight of `at` in `zone` (nil: the page's), or 0."
      def local_minutes(at, zone) do
        case local(at, zone: zone || Locale.time_zone()) do
          %Date{} -> 0
          nil -> 0
          t -> t.hour * 60 + t.minute
        end
      end

      @doc "The time zone of the page."
      def local_zone, do: Locale.time_zone()

      @doc "The locale of the page."
      def locale, do: Locale.locale()

      @doc """
      Where a controller formats (`controller "x.ts", format: true`): the
      page's locale (a BCP 47 tag), time zone and hour cycle, the JSON of the
      root's `data-format`, which the hook reads.
      """
      def page do
        JSON.encode!(%{
          locale: String.replace(Locale.locale(), "_", "-"),
          timeZone: Locale.time_zone(),
          hourCycle: Locale.hour_cycle()
        })
      end

      # The value as the page shows it: a date, a time or a naive date-time
      # as written; an instant in the zone (`zone: :keep`, its own offset).
      defp local(value, options) do
        zone = Keyword.get(options, :zone)

        case {parse(value, zone == :keep), zone} do
          {%DateTime{} = at, :keep} -> at
          {%DateTime{} = at, _} -> shift(at, if(is_binary(zone), do: zone, else: Locale.time_zone()))
          {other, _} -> other
        end
      end

      defp parse(%struct{} = v, _keep) when struct in [Date, Time, NaiveDateTime, DateTime], do: v

      defp parse(v, keep) when is_binary(v) do
        with {:error, _} <- iso_instant(v, keep),
             {:error, _} <- NaiveDateTime.from_iso8601(v),
             {:error, _} <- Date.from_iso8601(v),
             {:error, _} <- Time.from_iso8601(v) do
          nil
        else
          {:ok, parsed} -> parsed
        end
      end

      defp parse(_v, _keep), do: nil

      # An instant; with `keep`, the wall time of its own offset.
      defp iso_instant(v, keep) do
        case DateTime.from_iso8601(v) do
          {:ok, at, _} -> if keep, do: NaiveDateTime.from_iso8601(v), else: {:ok, at}
          error -> error
        end
      end

      defp instant(v) do
        case parse(v, false) do
          %DateTime{} = at -> at
          %NaiveDateTime{} = n -> DateTime.from_naive!(n, "Etc/UTC")
          _ -> nil
        end
      end

      defp shift(at, zone) do
        case DateTime.shift_zone(at, zone, Tz.TimeZoneDatabase) do
          {:ok, shifted} -> shifted
          _ -> at
        end
      end

      # The day of a date, or of a date-time in the page's zone.
      defp day(v) do
        case local(v, []) do
          %Time{} -> nil
          nil -> nil
          at -> to_date(at)
        end
      end

      defp to_date(%Date{} = d), do: d
      defp to_date(%{year: _, month: _, day: _} = at), do: Date.new!(at.year, at.month, at.day)

      defp wall_time(minutes, _options) when is_integer(minutes) and minutes >= 0,
        do: Time.new!(div(rem(minutes, 1440), 60), rem(minutes, 60), 0)

      defp wall_time(value, options) do
        case local(value, options) do
          %Date{} -> nil
          nil -> nil
          %Time{} = t -> t
          at -> Time.new!(at.hour, at.minute, at.second)
        end
      end

      defp date_format(options), do: if(fields?(options), do: {:skeleton, skeleton(options)}, else: Keyword.get(options, :style, :medium))

      defp time_format(options, default),
        do: if(fields?(options), do: {:skeleton, skeleton(options)}, else: Keyword.get(options, :style, default))

      # `skeleton:` (a CLDR skeleton string) as the fields it names, which
      # win over a style.
      defp with_skeleton(options) do
        case Keyword.pop(options, :skeleton) do
          {skeleton, rest} when is_binary(skeleton) ->
            Keyword.merge(rest, skeleton_fields(skeleton))

          {_, rest} ->
            rest
        end
      end

      defp skeleton_fields(skeleton) do
        ~r/([A-Za-z])\1*/
        |> Regex.scan(skeleton)
        |> Enum.flat_map(fn [run, letter] -> skeleton_field(letter, String.length(run)) end)
      end

      defp skeleton_field("y", 2), do: [year: :two_digit]
      defp skeleton_field("y", _), do: [year: :numeric]
      defp skeleton_field(m, n) when m in ["M", "L"], do: [month: Enum.at([:numeric, :two_digit, :short, :long], n - 1, :narrow)]
      defp skeleton_field("E", n), do: [weekday: Enum.at([:short, :short, :short, :long], n - 1, :narrow)]
      defp skeleton_field("d", n), do: [day: if(n == 1, do: :numeric, else: :two_digit)]
      defp skeleton_field(h, n) when h in ["j", "H", "h"], do: [hour: if(n == 1, do: :numeric, else: :two_digit)]
      defp skeleton_field("m", _), do: [minute: :two_digit]
      defp skeleton_field("s", _), do: [second: :two_digit]
      defp skeleton_field(_, _), do: []

      defp fields?(options),
        do: Enum.any?(~w(weekday year month day hour minute second)a, &Keyword.has_key?(options, &1))

      # A CLDR skeleton of the fields, as `Intl` names them.
      defp skeleton(options) do
        Enum.map_join(~w(year month weekday day hour minute second)a, fn field ->
          case {field, options[field]} do
            {_, nil} -> ""
            {:year, :numeric} -> "y"
            {:year, :two_digit} -> "yy"
            {:month, :numeric} -> "M"
            {:month, :two_digit} -> "MM"
            {:month, :short} -> "MMM"
            {:month, :long} -> "MMMM"
            {:month, :narrow} -> "MMMMM"
            {:weekday, :short} -> "EEE"
            {:weekday, :long} -> "EEEE"
            {:weekday, :narrow} -> "EEEEE"
            {:day, :numeric} -> "d"
            {:day, :two_digit} -> "dd"
            {:hour, :numeric} -> "j"
            {:hour, :two_digit} -> "jj"
            {:minute, _} -> "mm"
            {:second, _} -> "ss"
          end
        end)
      end

      defp fractions(options) do
        for {key, name} <- [min_fraction: :min_fractional_digits, max_fraction: :max_fractional_digits],
            value = options[key],
            value != nil,
            do: {name, value}
      end

      # The count of the largest unit that the seconds reach, as `Intl` and
      # the Solid runtime have it.
      defp relative_unit(seconds) do
        a = abs(seconds)

        {size, unit} =
          cond do
            a < 60 -> {1, :second}
            a < 3600 -> {60, :minute}
            a < 86_400 -> {3600, :hour}
            a < 86_400 * 7 -> {86_400, :day}
            a < 86_400 * 30 -> {86_400 * 7, :week}
            a < 86_400 * 365 -> {2_629_800, :month}
            true -> {31_557_600, :year}
          end

        {round(seconds / size), unit}
      end

      defp bytes_parts(size) when size < 1024, do: {:integer, size, "B"}
      defp bytes_parts(size), do: bytes_parts(size, 1)

      defp bytes_parts(size, unit) do
        base = Integer.pow(1024, unit)

        if unit < 4 and div(size + div(base, 2), base) >= 1024 do
          bytes_parts(size, unit + 1)
        else
          tenths = div(size * 10 + div(base, 2), base)
          name = Enum.at(~w(B KB MB GB TB), unit)
          if tenths < 100, do: {:tenths, tenths, name}, else: {:integer, div(size + div(base, 2), base), name}
        end
      end

      # A date or a time with plain spaces where CLDR has a narrow
      # no-break space (before "AM") or a thin space (around the dash of a
      # range), as the browsers' `Intl.DateTimeFormat` and Solid's
      # `format.ts` write it.
      defp run_dt(fun), do: fun |> run() |> String.replace(["\u202F", "\u2009"], " ")

      # The text in the page's locale (with its hour cycle), or in "en"
      # when `localize` cannot format in it.
      defp run(fun) do
        case fun.(Locale.cldr_locale()) do
          {:ok, text} ->
            text

          _ ->
            case fun.("en") do
              {:ok, text} -> text
              _ -> ""
            end
        end
      end
    end
    '''
    |> String.replace("__FORMAT__", inspect(module))
    |> String.replace("__LOCALE__", inspect(locale_module))
  end

  @doc """
  The JavaScript of a LiveView hook whose controller gets the page's
  formats (`controller "x.ts", format: true`): `pyroFormat(page)`, the
  functions of Solid's `ControllerFormat` (`datetimeRange`,
  `localMinutes`, `localZone`, `locale`) as `format.ts` computes them, in
  the locale, the zone and the hour cycle of `page`, the root's
  `data-format` (`<Lib>.Live.Format.page/0`).
  """
  def controller_js do
    ~S"""
    const pyroDateFormats = new Map();
    function pyroFormat(page) {
      const base = page.locale || "en";
      const tag = page.hourCycle ? `${base}-u-hc-${page.hourCycle}` : base;
      const pageZone = page.timeZone || "UTC";
      const intl = (options) => {
        const key = tag + JSON.stringify(options);
        let f = pyroDateFormats.get(key);
        if (!f) {
          f = new Intl.DateTimeFormat(tag, options);
          pyroDateFormats.set(key, f);
        }
        return f;
      };
      const ISO = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?)?(Z|[+-]\d{2}(?::?\d{2})?)?$/;
      const TIME = /^(\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?$/;
      // An instant (epoch ms), or a wall time: a date, a time or a naive
      // date-time, as written (in UTC).
      const parse = (value, keep) => {
        const t = TIME.exec(value);
        if (t) return { instant: false, ms: Date.UTC(1970, 0, 1, Number(t[1]), Number(t[2]), Number(t[3] ?? 0)), date: false };
        const m = ISO.exec(value);
        if (!m) return undefined;
        const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
        if (new Date(Date.UTC(y, mo - 1, d)).getUTCDate() !== d) return undefined;
        if (m[7] && !keep) {
          const ms = Date.parse(value.replace(" ", "T"));
          return Number.isNaN(ms) ? undefined : { instant: true, ms, date: true };
        }
        return { instant: false, ms: Date.UTC(y, mo - 1, d, Number(m[4] ?? 0), Number(m[5] ?? 0), Number(m[6] ?? 0)), date: true };
      };
      const digits = (v) => (v === undefined ? undefined : v === "two_digit" ? "2-digit" : "numeric");
      const skeletonFields = (skeleton) => {
        const out = {};
        for (const [run, letter] of skeleton.matchAll(/([A-Za-z])\1*/g)) {
          const n = run.length;
          if (letter === "y") out.year = n === 2 ? "two_digit" : "numeric";
          else if (letter === "M" || letter === "L") out.month = ["numeric", "two_digit", "short", "long"][n - 1] ?? "narrow";
          else if (letter === "E") out.weekday = n <= 3 ? "short" : n === 4 ? "long" : "narrow";
          else if (letter === "d") out.day = n === 1 ? "numeric" : "two_digit";
          else if (letter === "j" || letter === "H" || letter === "h") out.hour = n === 1 ? "numeric" : "two_digit";
          else if (letter === "m") out.minute = "two_digit";
          else if (letter === "s") out.second = "two_digit";
        }
        return out;
      };
      const fields = (o) => {
        const out = {};
        if (o.weekday) out.weekday = o.weekday;
        if (o.year) out.year = digits(o.year);
        if (o.month) out.month = o.month === "numeric" || o.month === "two_digit" ? digits(o.month) : o.month;
        if (o.day) out.day = digits(o.day);
        if (o.hour) out.hour = digits(o.hour);
        if (o.minute) out.minute = "2-digit";
        if (o.second) out.second = "2-digit";
        return out;
      };
      const hasFields = (o) => [o.weekday, o.year, o.month, o.day, o.hour, o.minute, o.second].some((v) => v !== undefined);
      // A plain space for CLDR's narrow no-break space (U+202F) and thin
      // space (U+2009), the two characters of the class, as `format.ts`.
      const spaced = (text) => text.replace(/[\u202F\u2009]/g, " ");
      const safe = (f) => {
        try {
          return f();
        } catch {
          return "";
        }
      };
      const localParts = (at, zone) => {
        const p = parse(at, false);
        if (!p) return undefined;
        const parts = (timeZone) =>
          Object.fromEntries(
            new Intl.DateTimeFormat("en-US", { timeZone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
              .formatToParts(new Date(p.ms))
              .map((x) => [x.type, x.value]),
          );
        let q;
        try {
          q = parts(p.instant ? zone : "UTC");
        } catch {
          q = parts("UTC");
        }
        return { day: `${q.year}-${q.month}-${q.day}`, minutes: Number(q.hour) * 60 + Number(q.minute) };
      };
      return {
        datetimeRange(from, to, given = {}, timeZone) {
          const o = given.skeleton ? { ...given, ...skeletonFields(given.skeleton) } : given;
          const a = parse(from, o.zone === "keep");
          const b = parse(to, o.zone === "keep");
          if (!a || !b || !a.date || !b.date) return "";
          const options = hasFields(o) ? fields(o) : { dateStyle: o.date ?? "medium", timeStyle: o.time ?? "short" };
          const where = a.instant ? (timeZone ?? pageZone) : "UTC";
          return spaced(
            safe(() => {
              const f = intl({ ...options, timeZone: where });
              return b.ms < a.ms ? f.format(new Date(a.ms)) : f.formatRange(new Date(a.ms), new Date(b.ms));
            }),
          );
        },
        localMinutes: (at, zone) => localParts(at, zone ?? pageZone)?.minutes ?? 0,
        localZone: () => pageZone,
        locale: () => base,
      };
    }
    """
  end

  # Solid ---------------------------------------------------------------------------

  @doc """
  The source of Solid's `format.ts`: `useFormat()`, whose functions format
  in the locale and the zone of the context (`useLocale()`) with `Intl`
  formatters cached per locale, zone and options; a shared clock for
  `live: true` relative times; `localDay` and `localMinutes`; and the
  standalone `format(value, kind, options?, locale?)` for code outside a
  component (in the given locale, else the browser's).
  """
  def ts(lib) do
    units =
      Enum.map_join(@units, " | ", &Jason.encode!(String.replace(Atom.to_string(&1), "_", "-")))

    ~S'''
    // Generated by Pyro from __LIB__. Do not edit.
    import { createSignal, getOwner, onCleanup } from "solid-js";
    import { useLocale, type HourCycle, type LocaleContextValue } from "./locale";

    type Style = "full" | "long" | "medium" | "short";
    type Width = "long" | "short" | "narrow";
    type Digits = "numeric" | "two_digit";

    /** The fields of a date, as `Intl` names them, or a style. */
    export interface DateOptions {
      style?: Style;
      weekday?: Width;
      year?: Digits;
      month?: Digits | Width;
      day?: Digits;
      /** "keep": an instant in its own offset, not the page's zone. */
      zone?: "keep";
      /** The fields as a CLDR skeleton ("yMMMd"), which win over a style. */
      skeleton?: string;
    }

    /** The fields of a time, or a style. */
    export interface TimeOptions {
      style?: Style;
      hour?: Digits;
      minute?: Digits;
      second?: Digits;
      zone?: "keep";
      /** The fields as a CLDR skeleton ("jm"), which win over a style. */
      skeleton?: string;
    }

    /** A date and a time: a style for each, or fields. */
    export interface DatetimeOptions extends Omit<DateOptions, "style">, Omit<TimeOptions, "style"> {
      date?: Style;
      time?: Style;
    }

    export interface NumberOptions {
      style?: "decimal" | "percent";
      notation?: "standard" | "compact";
      minFraction?: number;
      maxFraction?: number;
    }

    export interface CurrencyOptions {
      currency: string;
      display?: "symbol" | "narrow_symbol" | "code" | "name";
      minFraction?: number;
      maxFraction?: number;
    }

    /** A unit that `Intl` and CLDR both name. */
    export type Unit = __UNITS__;

    export interface UnitOptions {
      unit: Unit;
      display?: Width;
      minFraction?: number;
      maxFraction?: number;
    }

    export interface RelativeOptions {
      /** True: the text follows the page's clock. */
      live?: boolean;
      numeric?: "auto" | "always";
      style?: Width;
    }

    export interface ListOptions {
      type?: "conjunction" | "disjunction" | "unit";
      style?: Width;
    }

    /** The formats of `format/3`, in the locale and the zone of the context. */
    export interface Format {
      date(value: string, options?: DateOptions): string;
      time(value: string | number, options?: TimeOptions): string;
      datetime(value: string, options?: DatetimeOptions): string;
      dateRange(from: string, to: string, options?: DateOptions): string;
      /**
       * A range of two ISO dates or date-times, with the fields of
       * `options` (or a `date` and a `time` style), as `Intl` writes a
       * range ("Mon, Nov 2, 9:00 – 11:00 AM"); `from` alone when `to` is
       * before it. An instant shows in `zone`, the page's without one; a
       * date or a naive date-time as written.
       */
      datetimeRange(from: string, to: string, options?: DatetimeOptions, zone?: string): string;
      /** A number, or a decimal as its string (formatted exactly). */
      number(value: number | string, options?: NumberOptions): string;
      currency(value: number | string, options: CurrencyOptions): string;
      unit(value: number | string, options: UnitOptions): string;
      relative(value: string, options?: RelativeOptions): string;
      list(items: string[], options?: ListOptions): string;
      bytes(size: number): string;
      /** The day (ISO) of an ISO date or date-time in `zone`, the page's without one. */
      localDay(at: string, zone?: string): string;
      /** The minutes since midnight of an ISO date-time in `zone`, the page's without one. */
      localMinutes(at: string, zone?: string): number;
      /** The time zone of the page. */
      localZone(): string;
      /** The locale of the page. */
      locale(): string;
    }

    /**
     * The formats that a controller gets (`controller "x.ts", format:
     * true`): Solid's `useFormat()`, and in LiveView the same functions in
     * the locale, the zone and the hour cycle that the server wrote on the
     * root.
     */
    export type ControllerFormat = Pick<Format, "datetimeRange" | "localMinutes" | "localZone" | "locale">;

    const dates = new Map<string, Intl.DateTimeFormat>();
    const numbers = new Map<string, Intl.NumberFormat>();
    const relatives = new Map<string, Intl.RelativeTimeFormat>();
    const lists = new Map<string, Intl.ListFormat>();

    function dateFormat(locale: string, options: Intl.DateTimeFormatOptions): Intl.DateTimeFormat {
      const key = locale + JSON.stringify(options);
      let f = dates.get(key);
      if (!f) {
        f = new Intl.DateTimeFormat(locale, options);
        dates.set(key, f);
      }
      return f;
    }

    function numberFormat(locale: string, options: Intl.NumberFormatOptions): Intl.NumberFormat {
      const key = locale + JSON.stringify(options);
      let f = numbers.get(key);
      if (!f) {
        f = new Intl.NumberFormat(locale, options);
        numbers.set(key, f);
      }
      return f;
    }

    function relativeFormat(locale: string, options: Intl.RelativeTimeFormatOptions): Intl.RelativeTimeFormat {
      const key = locale + JSON.stringify(options);
      let f = relatives.get(key);
      if (!f) {
        f = new Intl.RelativeTimeFormat(locale, options);
        relatives.set(key, f);
      }
      return f;
    }

    function listFormat(locale: string, options: Intl.ListFormatOptions): Intl.ListFormat {
      const key = locale + JSON.stringify(options);
      let f = lists.get(key);
      if (!f) {
        f = new Intl.ListFormat(locale, options);
        lists.set(key, f);
      }
      return f;
    }

    // One clock per page for `live: true`: it ticks while a live relative
    // time shows, and stops with the last one.
    const [now, setNow] = createSignal(Date.now());
    let users = 0;
    let timer: ReturnType<typeof setInterval> | undefined;

    function liveNow(): number {
      if (typeof window !== "undefined" && getOwner()) {
        users += 1;
        if (timer === undefined) timer = setInterval(() => setNow(Date.now()), 30_000);
        onCleanup(() => {
          users -= 1;
          if (users === 0 && timer !== undefined) {
            clearInterval(timer);
            timer = undefined;
          }
        });
      }
      return now();
    }

    // A parsed value: an instant (epoch ms) or a wall time (a date, a time
    // or a naive date-time, formatted in UTC as written).
    type Parsed = { kind: "instant"; ms: number } | { kind: "wall"; ms: number; date: boolean; time: boolean };

    const ISO = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?)?(Z|[+-]\d{2}(?::?\d{2})?)?$/;
    const TIME = /^(\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?$/;

    function parse(value: string, keep: boolean): Parsed | undefined {
      const t = TIME.exec(value);
      if (t) return { kind: "wall", ms: Date.UTC(1970, 0, 1, Number(t[1]), Number(t[2]), Number(t[3] ?? 0)), date: false, time: true };
      const m = ISO.exec(value);
      if (!m) return undefined;
      const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
      const wall = Date.UTC(y, mo - 1, d, Number(m[4] ?? 0), Number(m[5] ?? 0), Number(m[6] ?? 0));
      if (new Date(Date.UTC(y, mo - 1, d)).getUTCDate() !== d) return undefined;
      if (m[7] && !keep) {
        const ms = Date.parse(value.replace(" ", "T"));
        return Number.isNaN(ms) ? undefined : { kind: "instant", ms };
      }
      return { kind: "wall", ms: wall, date: true, time: m[4] !== undefined };
    }

    const digits = (v: Digits | undefined): "numeric" | "2-digit" | undefined =>
      v === undefined ? undefined : v === "two_digit" ? "2-digit" : "numeric";

    function fields(o: DatetimeOptions): Intl.DateTimeFormatOptions {
      const out: Intl.DateTimeFormatOptions = {};
      if (o.weekday) out.weekday = o.weekday;
      if (o.year) out.year = digits(o.year);
      if (o.month) out.month = o.month === "numeric" || o.month === "two_digit" ? digits(o.month) : o.month;
      if (o.day) out.day = digits(o.day);
      if (o.hour) out.hour = digits(o.hour);
      if (o.minute) out.minute = "2-digit";
      if (o.second) out.second = "2-digit";
      return out;
    }

    // A CLDR skeleton's fields, as the LiveView runtime reads them: y, M
    // (or L), E, d, j (or H, h), m, s; other letters are ignored.
    function skeletonFields(skeleton: string): DatetimeOptions {
      const out: DatetimeOptions = {};
      for (const [run, letter] of skeleton.matchAll(/([A-Za-z])\1*/g)) {
        const n = run.length;
        if (letter === "y") out.year = n === 2 ? "two_digit" : "numeric";
        else if (letter === "M" || letter === "L") out.month = (["numeric", "two_digit", "short", "long"] as const)[n - 1] ?? "narrow";
        else if (letter === "E") out.weekday = n <= 3 ? "short" : n === 4 ? "long" : "narrow";
        else if (letter === "d") out.day = n === 1 ? "numeric" : "two_digit";
        else if (letter === "j" || letter === "H" || letter === "h") out.hour = n === 1 ? "numeric" : "two_digit";
        else if (letter === "m") out.minute = "two_digit";
        else if (letter === "s") out.second = "two_digit";
      }
      return out;
    }

    const withSkeleton = <T extends DatetimeOptions>(o: T): T & DatetimeOptions =>
      o.skeleton ? { ...o, ...skeletonFields(o.skeleton) } : o;

    const hasFields = (o: DatetimeOptions): boolean =>
      [o.weekday, o.year, o.month, o.day, o.hour, o.minute, o.second].some((v) => v !== undefined);

    function relativeUnit(seconds: number): [number, Intl.RelativeTimeFormatUnit] {
      const a = Math.abs(seconds);
      const [size, unit]: [number, Intl.RelativeTimeFormatUnit] =
        a < 60 ? [1, "second"] : a < 3600 ? [60, "minute"] : a < 86400 ? [3600, "hour"] : a < 86400 * 7 ? [86400, "day"] : a < 86400 * 30 ? [86400 * 7, "week"] : a < 86400 * 365 ? [2629800, "month"] : [31557600, "year"];
      const n = seconds / size;
      return [Math.sign(n) * Math.round(Math.abs(n)), unit];
    }

    function localParts(at: string, zone: string): { day: string; minutes: number } | undefined {
      const p = parse(at, false);
      if (!p) return undefined;
      const parts = (timeZone: string): Record<string, string> =>
        Object.fromEntries(
          dateFormat("en-US", { timeZone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
            .formatToParts(new Date(p.ms))
            .map((x) => [x.type, x.value]),
        );
      let q: Record<string, string>;
      try {
        q = parts(p.kind === "instant" ? zone : "UTC");
      } catch {
        q = parts("UTC");
      }
      return { day: `${q.year}-${q.month}-${q.day}`, minutes: Number(q.hour) * 60 + Number(q.minute) };
    }

    // A decimal is its string (as AshTypescript sends it): `Intl` formats a
    // numeric string exactly, so it is passed as it is.
    const amount = (value: number | string): number => value as number;

    // A date or a time with plain spaces where CLDR has a narrow no-break
    // space (before "AM") or a thin space (around the dash of a range), as
    // Chromium writes it and the LiveView runtime does: the same text in
    // every engine.
    const spaced = (text: string): string => text.replace(/[\u202F\u2009]/g, " ");

    type Where = Pick<LocaleContextValue, "locale" | "timeZone" | "hourCycle">;

    /** The formats of `format/3`, in the locale and the zone of the context. */
    export function useFormat(): Format {
      return formatter(useLocale());
    }

    /**
     * Where a standalone `format()` formats: a BCP 47 locale ("de"), or a
     * locale with a time zone and an hour cycle. Without one, the browser's
     * locale and zone.
     */
    export type FormatLocale = string | { locale: string; timeZone?: string; hourCycle?: HourCycle };

    interface Kinds {
      date: { value: string; options: [options?: DateOptions, locale?: FormatLocale] };
      time: { value: string | number; options: [options?: TimeOptions, locale?: FormatLocale] };
      datetime: { value: string; options: [options?: DatetimeOptions, locale?: FormatLocale] };
      dateRange: { value: [from: string, to: string]; options: [options?: DateOptions, locale?: FormatLocale] };
      number: { value: number | string; options: [options?: NumberOptions, locale?: FormatLocale] };
      currency: { value: number | string; options: [options: CurrencyOptions, locale?: FormatLocale] };
      unit: { value: number | string; options: [options: UnitOptions, locale?: FormatLocale] };
      relative: { value: string; options: [options?: RelativeOptions, locale?: FormatLocale] };
      list: { value: string[]; options: [options?: ListOptions, locale?: FormatLocale] };
      bytes: { value: number; options: [options?: Record<string, never>, locale?: FormatLocale] };
    }

    /** A kind of `format()`: the kinds of `format/3` in a template. */
    export type FormatKind = keyof Kinds;

    function where(locale: FormatLocale | undefined): Where {
      const given = typeof locale === "string" ? { locale } : locale;
      const fallback = typeof navigator === "undefined" ? "en" : navigator.language;
      const zone = given?.timeZone ?? new Intl.DateTimeFormat().resolvedOptions().timeZone;
      return { locale: () => given?.locale ?? fallback, timeZone: () => zone, hourCycle: () => given?.hourCycle };
    }

    const kinds: { [K in FormatKind]: (value: Kinds[K]["value"], ...options: Kinds[K]["options"]) => string } = {
      date: (value, options, locale) => formatter(where(locale)).date(value, options),
      time: (value, options, locale) => formatter(where(locale)).time(value, options),
      datetime: (value, options, locale) => formatter(where(locale)).datetime(value, options),
      dateRange: ([from, to], options, locale) => formatter(where(locale)).dateRange(from, to, options),
      number: (value, options, locale) => formatter(where(locale)).number(value, options),
      currency: (value, options, locale) => formatter(where(locale)).currency(value, options),
      unit: (value, options, locale) => formatter(where(locale)).unit(value, options),
      relative: (value, options, locale) => formatter(where(locale)).relative(value, options),
      list: (value, options, locale) => formatter(where(locale)).list(value, options),
      bytes: (value, _options, locale) => formatter(where(locale)).bytes(value),
    };

    /**
     * Formats a value outside a component, as `format/3` does in a
     * template: `format(1234.5, "number")`, `format(at, "date", { style:
     * "long" }, "de")`, `format(9.5, "currency", { currency: "EUR" }, {
     * locale: "de", timeZone: "Europe/Berlin" })`. Without a locale, in the
     * browser's locale and zone; inside a `LocaleProvider`, `useFormat()`
     * follows the page's.
     */
    export function format<K extends FormatKind>(value: Kinds[K]["value"], kind: K, ...options: Kinds[K]["options"]): string {
      return kinds[kind](value, ...options);
    }

    function formatter(context: Where): Format {
      const locale = (): string => {
        const cycle = context.hourCycle();
        return cycle ? `${context.locale()}-u-hc-${cycle}` : context.locale();
      };
      const zone = (p: Parsed): string => (p.kind === "instant" ? context.timeZone() : "UTC");
      const safe = (f: () => string): string => {
        try {
          return f();
        } catch {
          return "";
        }
      };

      const date = (value: string, given: DateOptions = {}): string => {
        const o = withSkeleton(given);
        const p = parse(value, o.zone === "keep");
        if (!p || (p.kind === "wall" && !p.date)) return "";
        const options: Intl.DateTimeFormatOptions = hasFields(o) ? fields(o) : { dateStyle: o.style ?? "medium" };
        return spaced(safe(() => dateFormat(locale(), { ...options, timeZone: zone(p) }).format(new Date(p.ms))));
      };

      return {
        date,
        time(value, given = {}) {
          const o = withSkeleton(given);
          const p = typeof value === "number" ? (Number.isInteger(value) && value >= 0 ? { kind: "wall" as const, ms: (value % 1440) * 60000, date: false, time: true } : undefined) : parse(value, o.zone === "keep");
          if (!p || (p.kind === "wall" && !p.time)) return "";
          const options: Intl.DateTimeFormatOptions = hasFields(o) ? fields(o) : { timeStyle: o.style ?? "short" };
          return spaced(safe(() => dateFormat(locale(), { ...options, timeZone: zone(p) }).format(new Date(p.ms))));
        },
        datetime(value, given = {}) {
          const o = withSkeleton(given);
          const p = parse(value, o.zone === "keep");
          if (!p || (p.kind === "wall" && !p.date)) return "";
          const options: Intl.DateTimeFormatOptions = hasFields(o) ? fields(o) : { dateStyle: o.date ?? "medium", timeStyle: o.time ?? "short" };
          return spaced(safe(() => dateFormat(locale(), { ...options, timeZone: zone(p) }).format(new Date(p.ms))));
        },
        dateRange(from, to, o = {}) {
          // The days of the two values, an instant's in the page's zone.
          const da = localParts(from, context.timeZone())?.day ?? "";
          const db = localParts(to, context.timeZone())?.day ?? "";
          const a = parse(da, false);
          const b = parse(db, false);
          if (!a || !b) return "";
          if (a.ms === b.ms) return date(da, o);
          const options: Intl.DateTimeFormatOptions = hasFields(o) ? fields(o) : { dateStyle: o.style ?? "medium" };
          return spaced(safe(() => dateFormat(locale(), { ...options, timeZone: "UTC" }).formatRange(new Date(a.ms), new Date(b.ms))));
        },
        datetimeRange(from, to, given = {}, timeZone) {
          const o = withSkeleton(given);
          const a = parse(from, o.zone === "keep");
          const b = parse(to, o.zone === "keep");
          if (!a || !b || (a.kind === "wall" && !a.date) || (b.kind === "wall" && !b.date)) return "";
          const options: Intl.DateTimeFormatOptions = hasFields(o) ? fields(o) : { dateStyle: o.date ?? "medium", timeStyle: o.time ?? "short" };
          const where = a.kind === "instant" ? (timeZone ?? context.timeZone()) : "UTC";
          return spaced(
            safe(() => {
              const f = dateFormat(locale(), { ...options, timeZone: where });
              return b.ms < a.ms ? f.format(new Date(a.ms)) : f.formatRange(new Date(a.ms), new Date(b.ms));
            }),
          );
        },
        number(value, o = {}) {
          return safe(() =>
            numberFormat(locale(), {
              style: o.style ?? "decimal",
              notation: o.notation ?? "standard",
              minimumFractionDigits: o.minFraction,
              maximumFractionDigits: o.maxFraction,
            }).format(amount(value)),
          );
        },
        currency(value, o) {
          const display = o.display === "narrow_symbol" ? "narrowSymbol" : (o.display ?? "symbol");
          return safe(() =>
            numberFormat(locale(), {
              style: "currency",
              currency: o.currency,
              currencyDisplay: display,
              minimumFractionDigits: o.minFraction,
              maximumFractionDigits: o.maxFraction,
            }).format(amount(value)),
          );
        },
        unit(value, o) {
          return safe(() =>
            numberFormat(locale(), {
              style: "unit",
              unit: o.unit,
              unitDisplay: o.display ?? "short",
              minimumFractionDigits: o.minFraction,
              maximumFractionDigits: o.maxFraction,
            }).format(amount(value)),
          );
        },
        relative(value, o = {}) {
          const p = parse(value, false);
          if (!p) return "";
          const at = o.live ? liveNow() : Date.now();
          const [n, unit] = relativeUnit((p.ms - at) / 1000);
          return safe(() => relativeFormat(locale(), { numeric: o.numeric ?? "auto", style: o.style ?? "long" }).format(n, unit));
        },
        list(items, o = {}) {
          return safe(() => listFormat(locale(), { type: o.type ?? "conjunction", style: o.style ?? "long" }).format(items));
        },
        bytes(size) {
          if (size < 1024) return `${size} B`;
          let unit = 1;
          let base = 1024;
          while (unit < 4 && Math.floor((size + base / 2) / base) >= 1024) {
            unit += 1;
            base *= 1024;
          }
          const name = ["B", "KB", "MB", "GB", "TB"][unit];
          const tenths = Math.floor((size * 10 + base / 2) / base);
          return tenths < 100
            ? `${numberFormat(locale(), { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(tenths / 10)} ${name}`
            : `${Math.floor((size + base / 2) / base)} ${name}`;
        },
        localDay: (at, zone) => localParts(at, zone ?? context.timeZone())?.day ?? "",
        localMinutes: (at, zone) => localParts(at, zone ?? context.timeZone())?.minutes ?? 0,
        localZone: () => context.timeZone(),
        locale: () => context.locale(),
      };
    }
    '''
    |> String.replace("__LIB__", inspect(lib.module))
    |> String.replace("__UNITS__", units)
  end
end
