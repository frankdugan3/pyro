defmodule Brewery.ErrorCatalogue do
  @moduledoc """
  The German messages of Ash's errors (MessageFormat 2), for
  `AshLocalize.translate_error/2` (`config :ash_localize, error_catalogue:`).
  Other locales and messages come from ash_localize's own catalogue; a
  message without a translation is its English text with its values in the
  user's locale.
  """
  @behaviour AshLocalize.ErrorMessage.Catalogue

  alias AshLocalize.ErrorMessage.Catalogue.Builtin

  @de %{
    "is required" => "ist erforderlich",
    "has already been taken" => "ist bereits vergeben",
    "is invalid" => "ist ungültig",
    "length must be less than or equal to %{max}" =>
      "darf höchstens {$max :number} Zeichen lang sein",
    "length must be greater than or equal to %{min}" =>
      "muss mindestens {$min :number} Zeichen lang sein",
    "must be less than or equal to %{max}" => "darf höchstens {$max :number} sein",
    "must be greater than or equal to %{min}" => "muss mindestens {$min :number} sein",
    "must be at most %{max}" => "darf höchstens {$max :number} sein",
    "must be at least %{min}" => "muss mindestens {$min :number} sein"
  }

  @impl true
  def fetch(msgid, "de" <> _), do: Map.fetch(@de, msgid)
  def fetch(msgid, locale), do: Builtin.fetch(msgid, locale)
end
