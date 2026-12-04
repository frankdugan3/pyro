defmodule Pyro.Keys.Shortcut do
  @moduledoc """
  A command (`:shortcut="new_batch: N"`): its `id` (a name, unique in the
  template), its `keys` (`Pyro.Keys` alternatives, each a key or a
  sequence), `text` (canonical), and `label`, the help text after `#`, or
  nil (the help then shows the control's own text).
  """
  defstruct [:id, :keys, :text, :label, :line, :column]
end

defmodule Pyro.Keys.ShortcutSyntax do
  @moduledoc """
  The syntax of `:shortcut` (`Pyro.Keys.Extension`): `id: keys`, with `|`
  between alternatives, a space between the keys of a sequence, and an
  optional label after `#`.

      <Button :shortcut="new_batch: N" ...>New batch</Button>
      <Button :shortcut="palette: Mod+K | /  # Search" ...>Search</Button>
      <Link :shortcut="go_batches: G B" href="/batches">Batches</Link>
  """
  use Pyro.Template.Syntax

  alias Pyro.Keys.{KeymapSyntax, Shortcut}

  @impl true
  def parse(parts, ctx) do
    case Enum.find(parts, &match?({:expr, _, _}, &1)) do
      {:expr, _, pos} ->
        {:error, "`:shortcut` is `id: keys`, without `{...}`.", Map.take(pos, [:line, :column])}

      nil ->
        text = ctx.text
        lead = byte_size(text) - byte_size(String.trim_leading(text))
        {body, label} = split_label(text)
        shortcut(String.split(body, ":", parts: 2), label, lead, ctx)
    end
  end

  defp shortcut([id, keys], label, lead, ctx) do
    id = String.trim(id)

    with :ok <- id(id, ctx, lead),
         {:ok, parsed} <- keys(keys, ctx, lead + byte_size(id) + 1) do
      pos = Syntax.position(ctx, lead)

      {:ok,
       %Shortcut{
         id: String.to_atom(id),
         keys: parsed,
         text: Pyro.Keys.text(parsed),
         label: label,
         line: pos.line,
         column: pos.column
       }}
    end
  end

  defp shortcut([_], _label, lead, ctx),
    do: {:error, "`:shortcut` is `id: keys`, such as `new_batch: N`.", Syntax.position(ctx, lead)}

  defp split_label(text) do
    case String.split(text, "#", parts: 2) do
      [body, label] ->
        label = String.trim(label)
        {body, if(label == "", do: nil, else: label)}

      [body] ->
        {body, nil}
    end
  end

  defp id(id, ctx, offset) do
    if Regex.match?(~r/^[a-z][a-z0-9_]*$/, id),
      do: :ok,
      else:
        {:error, "`#{id}` is not a command id: use snake_case, such as `new_batch`.",
         Syntax.position(ctx, offset)}
  end

  defp keys(text, ctx, offset) do
    offset = offset + byte_size(text) - byte_size(String.trim_leading(text))

    case Pyro.Keys.parse(text) do
      {:ok, keys} -> {:ok, keys}
      {:error, message} -> {:error, message, Syntax.position(ctx, offset)}
    end
  end

  @impl true
  def format(%Shortcut{} = s, _opts) do
    line = "#{s.id}: #{s.text}"
    [if(s.label, do: line <> "  # " <> s.label, else: line)]
  end

  @impl true
  def highlight(text) do
    {body, comment} =
      case :binary.match(text, "#") do
        {at, _} -> {binary_part(text, 0, at), [{at, byte_size(text), "comment"}]}
        :nomatch -> {text, []}
      end

    case :binary.match(body, ":") do
      {colon, _} ->
        id = binary_part(body, 0, colon)
        lead = byte_size(id) - byte_size(String.trim_leading(id))
        size = byte_size(String.trim(id))

        id_tokens = if size > 0, do: [{lead, lead + size, "variable"}], else: []

        id_tokens ++
          [{colon, colon + 1, "punctuation.delimiter"}] ++
          KeymapSyntax.key_tokens(
            binary_part(body, colon + 1, byte_size(body) - colon - 1),
            colon + 1
          ) ++ comment

      :nomatch ->
        comment
    end
  end
end
