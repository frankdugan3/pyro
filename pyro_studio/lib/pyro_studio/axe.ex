defmodule Pyro.Studio.Axe do
  @moduledoc """
  axe-core, the accessibility checker of the `a11y_audit` tool.

  axe-core is the one third-party script that Studio serves, and it is only
  for checks. `Pyro.NPM` fetches the version of `config :pyro, :npm` (the key
  `"axe-core"`) into `Pyro.NPM.dir("axe-core")`. No Node is needed. The fetch
  happens on demand, the first time an audit needs the script.

  `Pyro.Studio.Web.AxeController` serves `axe.min.js` at `url/0`. The capture
  stage loads it into the preview frame only while an audit runs.

  Options in `config :pyro_studio`: `:axe_dir` sets the package directory,
  and `axe_install: false` stops the fetch.
  """

  @path "/vendor/axe-core/axe.min.js"

  @doc "The pinned version from `config :pyro, :npm`, or `nil`."
  def version do
    :pyro |> Application.get_env(:npm, []) |> Keyword.get(:"axe-core")
  end

  @doc "The package directory."
  def dir do
    Application.get_env(:pyro_studio, :axe_dir) || npm_dir()
  end

  @doc "The path of `axe.min.js` on disk."
  def script, do: Path.join(dir(), "axe.min.js")

  @doc "The URL path of the script on the Studio server, with the version as the query."
  def url, do: "#{@path}?v=#{installed_version() || version() || "none"}"

  @doc "The version in the package's `package.json`, or `nil`."
  def installed_version do
    with {:ok, json} <- File.read(Path.join(dir(), "package.json")),
         {:ok, %{"version" => version}} <- Jason.decode(json) do
      version
    else
      _ -> nil
    end
  end

  @doc """
  Makes sure that the pinned version is on disk, and fetches it if not.
  Returns `{:ok, path}` or `{:error, message}`.
  """
  def ensure do
    :global.trans({{__MODULE__, :install}, self()}, &do_ensure/0)
  end

  defp do_ensure do
    pinned = version()

    cond do
      File.regular?(script()) and (pinned == nil or installed_version() == pinned) ->
        {:ok, script()}

      pinned == nil ->
        {:error, missing("no version is pinned")}

      Application.get_env(:pyro_studio, :axe_install, true) != true ->
        {:error, missing("the fetch is off (axe_install: false)")}

      not npm?() ->
        {:error, missing("Pyro.NPM is not loaded")}

      true ->
        install(pinned)
    end
  end

  defp install(pinned) do
    npm().install!("axe-core", pinned)

    if File.regular?(script()),
      do: {:ok, script()},
      else: {:error, missing("the package has no axe.min.js")}
  rescue
    error -> {:error, missing("the fetch failed: #{Exception.message(error)}")}
  end

  defp missing(why) do
    "axe-core is not installed at #{dir()}: #{why}. " <>
      ~s(Pin it with `config :pyro, :npm, "axe-core": "4.14.0"` in the Studio config, ) <>
      "then run `mix pyro.npm.install` in pyro_studio or call a11y_audit again."
  end

  # Pyro is a dev and test dependency only, so the module may be absent.
  defp npm, do: Pyro.NPM
  defp npm?, do: Code.ensure_loaded?(npm())

  defp npm_dir do
    if npm?(),
      do: npm().dir("axe-core"),
      else: Path.expand("../../_build/npm/node_modules/axe-core", __DIR__)
  end
end
