defmodule PyroManiac.Solid.Locale do
  @moduledoc """
  The page's locale on the server: a plug that reads the `x-pyro-locale`
  header, which the Solid client sends with every RPC call and companion
  request, and puts the locale into the Ash context of the request
  (`Ash.PlugHelpers.set_context/2`, `%{locale: "de"}`) and into the app's
  Gettext backend (`PyroManiac.Gettext.put_locale/1`).

  AshTypescript's RPC and the companion (`PyroManiac.Solid.Plug`) run every
  read and action with that context, so `ash_localize`'s `Format*`
  calculations, its error messages and the policies see the user's locale.
  Put it in the pipeline of the RPC endpoints and the companion, after the
  actor:

      pipeline :rpc do
        plug :accepts, ["json"]
        plug :fetch_session
        plug :protect_from_forgery
        plug :load_from_session
        plug PyroManiac.Solid.Locale
      end

  A header that is not a locale tag (`de`, `pt-BR`, `zh-Hant-TW`) is
  ignored.
  """
  @moduledoc group: "PyroManiac"
  @behaviour Plug

  @tag ~r/\A[A-Za-z]{2,8}(-[A-Za-z0-9]{1,8}){0,4}\z/

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    case locale(conn) do
      nil ->
        conn

      locale ->
        PyroManiac.Gettext.put_locale(locale)
        context = Ash.PlugHelpers.get_context(conn) || %{}
        Ash.PlugHelpers.set_context(conn, Map.put(context, :locale, locale))
    end
  end

  @doc """
  The locale of a request: its `x-pyro-locale` header when it is a locale
  tag, else nil.
  """
  def locale(conn) do
    case Plug.Conn.get_req_header(conn, "x-pyro-locale") do
      [locale | _] -> if Regex.match?(@tag, locale), do: locale
      [] -> nil
    end
  end
end
