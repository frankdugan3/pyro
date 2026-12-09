defmodule Pyro.Components.PreferencesBootTest do
  # The generated LiveView `PreferencesBoot` (`<.preferences_boot />`): its
  # inline script takes the nonce of the page's content security policy.
  use ExUnit.Case, async: true

  test "the boot script takes the nonce of the content security policy" do
    lib = Pyro.Library.Info.ir(Pyro.Components)

    {_path, source} =
      lib
      |> Pyro.Emitter.LiveView.emit([])
      |> Enum.find(fn {path, _} -> String.ends_with?(path, "/preferences_boot.ex") end)

    assert source =~ "attr :nonce, :string"
    assert source =~ "default: nil"
    assert source =~ "<script nonce={@nonce} phx-no-curly-interpolation>"
  end
end
