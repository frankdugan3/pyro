defmodule PyroManiac.KanBan.PostgresExtension do
  @moduledoc """
  AshPostgres custom extension that installs the `pyro_fractional_key_between`
  PL/pgSQL function for atomic kanban card ordering, and the rank functions
  of a move (`pyro_kanban_compute_rank` for `PyroManiac.KanBan`,
  `pyro_order_compute_rank` for `PyroManiac.Ordering`).

  Add it to the `installed_extensions/0` of the repo, then generate the
  migrations (`mix ash_postgres.generate_migrations`):

      def installed_extensions do
        ["ash-functions", PyroManiac.KanBan.PostgresExtension]
      end

  The latest version is 5. The rank functions compare the lane and the scope
  as text (`%I::text = $1`), so a lane or a scope column of any type works:
  a `uuid` (a lane that is a record, a scope that is a foreign key), an
  enum, or a string. The ranks compare with `COLLATE "C"`.

  `install/1` upgrades a database from any earlier version (1 to 5) to
  the latest: the generated migration replaces (`CREATE OR REPLACE`) each
  function that changed after that version. `install(0)` installs them all.

  ## Versions

  - 1: the first version.
  - 2: `pyro_fractional_key_between` compares the keys with `COLLATE "C"`.
    Version 1 used the collation of the database. Then a card could not
    move before the first card of a lane (`midpoint overflow`).
  - 3: `pyro_order_compute_rank`, the rank of a move of
    `PyroManiac.Ordering`, with an optional scope.
  - 4: the rank functions compare the lane and the scope as text. Version 3
    compared a `uuid` column (a lane that is a record, a scope that is a
    foreign key) with a text, which Postgres refuses.
  - 5: `pyro_order_compute_rank` without a scope keeps its condition in
    parentheses. Version 4 read `$1 IS NULL OR TRUE AND ...`, which held for
    every record (the moved one and the ranks past the target), so a move
    before or after a record failed (`prev must be less than next`).
  - 6: `pyro_order_compute_rank` compares the scope with `IS NOT DISTINCT
    FROM`, so a nil scope (the top level of a tree, `PyroManiac.Ordering`'s
    `parent`) is a scope of its own. Version 5 matched no record there.
  """

  use AshPostgres.CustomExtension,
    name: "pyro_kanban",
    latest_version: 6

  @base_digits "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

  @impl true
  def install(0) do
    Enum.map_join(sql_functions(), "\n\n", fn {_name, sql} ->
      "execute(#{inspect(sql)})"
    end)
  end

  # An upgrade from a version to the latest. `CREATE OR REPLACE` replaces
  # each function that changed after that version: the main function in 2,
  # the rank function of `PyroManiac.Ordering` in 3, both rank functions in
  # 4, and the rank function of `PyroManiac.Ordering` in 5 and 6.
  def install(1),
    do: executes([main_function(), compute_rank_function(), compute_order_function()])

  def install(2), do: executes([compute_rank_function(), compute_order_function()])
  def install(3), do: executes([compute_rank_function(), compute_order_function()])
  def install(4), do: executes([compute_order_function()])
  def install(5), do: executes([compute_order_function()])

  defp executes(sqls), do: Enum.map_join(sqls, "\n\n", &"execute(#{inspect(&1)})")

  @impl true
  def uninstall(_version) do
    sql_functions()
    |> Enum.reverse()
    |> Enum.map_join("\n", fn {name, _sql} ->
      ~s[execute("DROP FUNCTION IF EXISTS #{name}")]
    end)
  end

  # The functions of the latest version: `{signature, CREATE OR REPLACE}`.
  @doc false
  def sql_functions do
    [
      {"pyro_fi_get_integer_part(text)", get_integer_part()},
      {"pyro_fi_smallest_integer()", smallest_integer()},
      {"pyro_fi_largest_integer()", largest_integer()},
      {"pyro_fi_increment_integer(text)", increment_integer()},
      {"pyro_fi_decrement_integer(text)", decrement_integer()},
      {"pyro_fi_midpoint(text, text, text, int)", midpoint()},
      {"pyro_fractional_key_between(text, text)", main_function()},
      {"pyro_kanban_compute_rank(text, text, text, text, text, text, text)",
       compute_rank_function()},
      {"pyro_order_compute_rank(text, text, text, text, text, text, text)",
       compute_order_function()}
    ]
  end

  defp get_integer_part do
    """
    CREATE OR REPLACE FUNCTION pyro_fi_get_integer_part(key text)
    RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $fn$
    DECLARE head int; int_len int;
    BEGIN
      head := ascii(substring(key FROM 1 FOR 1));
      IF head >= ascii('a') AND head <= ascii('z') THEN int_len := head - ascii('a') + 2;
      ELSIF head >= ascii('A') AND head <= ascii('Z') THEN int_len := ascii('Z') - head + 2;
      ELSE RAISE EXCEPTION 'invalid key head: %', chr(head);
      END IF;
      RETURN substring(key FROM 1 FOR int_len);
    END; $fn$
    """
  end

  defp smallest_integer do
    "CREATE OR REPLACE FUNCTION pyro_fi_smallest_integer() RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $fn$ SELECT 'A' || repeat('0', 26); $fn$"
  end

  defp largest_integer do
    "CREATE OR REPLACE FUNCTION pyro_fi_largest_integer() RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $fn$ SELECT 'z' || repeat('z', 26); $fn$"
  end

  defp increment_integer do
    bd = @base_digits

    """
    CREATE OR REPLACE FUNCTION pyro_fi_increment_integer(x text)
    RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $fn$
    DECLARE
      bd text := '#{bd}';
      base int := 62; head int; digits text; i int; val int; new_head int; new_len int;
    BEGIN
      IF x = pyro_fi_largest_integer() THEN RETURN NULL; END IF;
      head := ascii(substring(x FROM 1 FOR 1));
      digits := substring(x FROM 2);
      FOR i IN REVERSE length(digits)..1 LOOP
        val := position(substring(digits FROM i FOR 1) IN bd) - 1;
        IF val + 1 < base THEN
          RETURN chr(head) || substring(digits FROM 1 FOR i-1) || substring(bd FROM val+2 FOR 1) || substring(digits FROM i+1);
        END IF;
        digits := substring(digits FROM 1 FOR i-1) || '0' || substring(digits FROM i+1);
      END LOOP;
      IF head = ascii('Z') THEN RETURN 'a0'; END IF;
      IF head < ascii('z') THEN
        new_head := head + 1;
        IF new_head >= ascii('a') THEN new_len := new_head - ascii('a') + 2;
        ELSE new_len := ascii('Z') - new_head + 2; END IF;
        RETURN chr(new_head) || repeat('0', new_len - 1);
      END IF;
      RETURN NULL;
    END; $fn$
    """
  end

  defp decrement_integer do
    bd = @base_digits

    """
    CREATE OR REPLACE FUNCTION pyro_fi_decrement_integer(x text)
    RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $fn$
    DECLARE
      bd text := '#{bd}';
      base int := 62; head int; digits text; i int; val int; new_head int; new_len int;
    BEGIN
      IF x = pyro_fi_smallest_integer() THEN RETURN NULL; END IF;
      head := ascii(substring(x FROM 1 FOR 1));
      digits := substring(x FROM 2);
      FOR i IN REVERSE length(digits)..1 LOOP
        val := position(substring(digits FROM i FOR 1) IN bd) - 1;
        IF val - 1 >= 0 THEN
          RETURN chr(head) || substring(digits FROM 1 FOR i-1) || substring(bd FROM val FOR 1) || substring(digits FROM i+1);
        END IF;
        digits := substring(digits FROM 1 FOR i-1) || substring(bd FROM base FOR 1) || substring(digits FROM i+1);
      END LOOP;
      IF head = ascii('a') THEN RETURN 'Z' || repeat(substring(bd FROM base FOR 1), ascii('Z') - ascii('Z') + 1); END IF;
      IF head > ascii('A') THEN
        new_head := head - 1;
        IF new_head >= ascii('a') THEN new_len := new_head - ascii('a') + 2;
        ELSE new_len := ascii('Z') - new_head + 2; END IF;
        RETURN chr(new_head) || repeat(substring(bd FROM base FOR 1), new_len - 1);
      END IF;
      RETURN NULL;
    END; $fn$
    """
  end

  defp midpoint do
    """
    CREATE OR REPLACE FUNCTION pyro_fi_midpoint(a text, b text, bd text, base int)
    RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $fn$
    DECLARE
      pos int := 1; max_len int; a_val int; b_val int; mid int; result text := '';
    BEGIN
      max_len := greatest(coalesce(length(a), 0), coalesce(length(b), 0)) + 1;
      LOOP
        IF pos > max_len + 10 THEN RAISE EXCEPTION 'midpoint overflow'; END IF;
        IF pos <= coalesce(length(a), 0) THEN a_val := position(substring(a FROM pos FOR 1) IN bd) - 1;
        ELSE a_val := 0; END IF;
        IF b IS NULL THEN b_val := base;
        ELSIF pos <= length(b) THEN b_val := position(substring(b FROM pos FOR 1) IN bd) - 1;
        ELSE b_val := 0; END IF;
        IF a_val = b_val THEN
          result := result || substring(bd FROM a_val+1 FOR 1); pos := pos + 1; CONTINUE;
        END IF;
        IF b_val - a_val > 1 THEN
          mid := (a_val + b_val) / 2;
          RETURN result || substring(bd FROM mid+1 FOR 1);
        END IF;
        result := result || substring(bd FROM a_val+1 FOR 1);
        b := NULL; pos := pos + 1;
      END LOOP;
    END; $fn$
    """
  end

  defp main_function do
    bd = @base_digits

    """
    CREATE OR REPLACE FUNCTION pyro_fractional_key_between(prev text, next text)
    RETURNS text LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $fn$
    DECLARE
      ia text; ib text; fa text; fb text; incremented text;
    BEGIN
      IF prev IS NULL AND next IS NULL THEN RETURN 'a0'; END IF;

      -- Each comparison of two keys uses COLLATE "C" (the order of the bytes).
      -- With the collation of the database, 'a' and 'A' sort near each other,
      -- and the keys are not in the order of the index.
      IF prev IS NULL THEN
        ia := pyro_fi_get_integer_part(next);
        fb := substring(next FROM length(ia) + 1);
        IF ia COLLATE "C" > pyro_fi_smallest_integer() THEN RETURN pyro_fi_decrement_integer(ia);
        ELSE RETURN ia || pyro_fi_midpoint('', fb, '#{bd}', 62);
        END IF;
      END IF;

      IF next IS NULL THEN
        ia := pyro_fi_get_integer_part(prev);
        fa := substring(prev FROM length(ia) + 1);
        incremented := pyro_fi_increment_integer(ia);
        IF incremented IS NOT NULL THEN RETURN incremented;
        ELSE RETURN ia || fa || substring('#{bd}' FROM 32 FOR 1);
        END IF;
      END IF;

      IF prev COLLATE "C" >= next THEN
        RAISE EXCEPTION 'prev must be less than next';
      END IF;

      ia := pyro_fi_get_integer_part(prev);
      fa := substring(prev FROM length(ia) + 1);
      ib := pyro_fi_get_integer_part(next);
      fb := substring(next FROM length(ib) + 1);

      IF ia = ib THEN
        RETURN ia || pyro_fi_midpoint(fa, fb, '#{bd}', 62);
      END IF;

      incremented := pyro_fi_increment_integer(ia);
      IF incremented IS NOT NULL AND incremented COLLATE "C" < next THEN RETURN incremented; END IF;

      RETURN ia || pyro_fi_midpoint(fa, NULL, '#{bd}', 62);
    END; $fn$
    """
  end

  defp compute_rank_function do
    """
    CREATE OR REPLACE FUNCTION pyro_kanban_compute_rank(
      p_table text,
      p_lane_col text,
      p_priority_col text,
      p_lane_value text,
      p_record_id text,
      p_target_id text,
      p_position text
    )
    RETURNS text LANGUAGE plpgsql STABLE PARALLEL SAFE AS $fn$
    DECLARE
      prev_rank text;
      next_rank text;
      target_rank text;
    BEGIN
      IF p_position = 'last' OR p_target_id IS NULL THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE %I::text = $1 AND id != $2::uuid ORDER BY %I COLLATE "C" DESC LIMIT 1',
          p_priority_col, p_table, p_lane_col, p_priority_col
        ) INTO prev_rank USING p_lane_value, p_record_id;
        RETURN pyro_fractional_key_between(prev_rank, NULL);
      END IF;

      EXECUTE format('SELECT %I FROM %I WHERE id = $1::uuid', p_priority_col, p_table)
        INTO target_rank USING p_target_id;

      IF p_position = 'before' THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE %I::text = $1 AND id != $2::uuid AND %I COLLATE "C" < $3 ORDER BY %I COLLATE "C" DESC LIMIT 1',
          p_priority_col, p_table, p_lane_col, p_priority_col, p_priority_col
        ) INTO prev_rank USING p_lane_value, p_record_id, target_rank;
        RETURN pyro_fractional_key_between(prev_rank, target_rank);
      END IF;

      IF p_position = 'after' THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE %I::text = $1 AND id != $2::uuid AND %I COLLATE "C" > $3 ORDER BY %I COLLATE "C" ASC LIMIT 1',
          p_priority_col, p_table, p_lane_col, p_priority_col, p_priority_col
        ) INTO next_rank USING p_lane_value, p_record_id, target_rank;
        RETURN pyro_fractional_key_between(target_rank, next_rank);
      END IF;

      RETURN pyro_fractional_key_between(NULL, NULL);
    END; $fn$
    """
  end

  # The rank of a move of `PyroManiac.Ordering`: as `pyro_kanban_compute_rank`,
  # with an optional scope (`p_scope_col` `NULL`: one order).
  defp compute_order_function do
    """
    CREATE OR REPLACE FUNCTION pyro_order_compute_rank(
      p_table text,
      p_scope_col text,
      p_rank_col text,
      p_scope_value text,
      p_record_id text,
      p_target_id text,
      p_position text
    )
    RETURNS text LANGUAGE plpgsql STABLE PARALLEL SAFE AS $fn$
    DECLARE
      prev_rank text;
      next_rank text;
      target_rank text;
      -- In parentheses: the conditions after it are ANDed to it.
      scope_cond text := CASE
        WHEN p_scope_col IS NULL THEN '($1::text IS NULL OR TRUE)'
        ELSE format('(%I::text IS NOT DISTINCT FROM $1)', p_scope_col)
      END;
    BEGIN
      IF p_position = 'last' OR p_target_id IS NULL THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE ' || scope_cond || ' AND id != $2::uuid ORDER BY %I COLLATE "C" DESC LIMIT 1',
          p_rank_col, p_table, p_rank_col
        ) INTO prev_rank USING p_scope_value, p_record_id;
        RETURN pyro_fractional_key_between(prev_rank, NULL);
      END IF;

      EXECUTE format('SELECT %I FROM %I WHERE id = $1::uuid', p_rank_col, p_table)
        INTO target_rank USING p_target_id;

      IF p_position = 'before' THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE ' || scope_cond || ' AND id != $2::uuid AND %I COLLATE "C" < $3 ORDER BY %I COLLATE "C" DESC LIMIT 1',
          p_rank_col, p_table, p_rank_col, p_rank_col
        ) INTO prev_rank USING p_scope_value, p_record_id, target_rank;
        RETURN pyro_fractional_key_between(prev_rank, target_rank);
      END IF;

      IF p_position = 'after' THEN
        EXECUTE format(
          'SELECT %I FROM %I WHERE ' || scope_cond || ' AND id != $2::uuid AND %I COLLATE "C" > $3 ORDER BY %I COLLATE "C" ASC LIMIT 1',
          p_rank_col, p_table, p_rank_col, p_rank_col
        ) INTO next_rank USING p_scope_value, p_record_id, target_rank;
        RETURN pyro_fractional_key_between(target_rank, next_rank);
      END IF;

      RETURN pyro_fractional_key_between(NULL, NULL);
    END; $fn$
    """
  end
end
