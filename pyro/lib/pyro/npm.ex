defmodule Pyro.NPM do
  @moduledoc """
  Fetches packages from the npm registry, with no Node or npm.

  Pyro uses it for the tools and the test scripts that come from npm: the
  native TypeScript compiler (`Pyro.TypeScript`), axe-core, and the
  frameworks of the Brewery demo. Each package is pinned to a version. The
  fetch checks the registry signature of the package and the integrity hash
  of the tarball, as the Hex `esbuild` package does.

  Packages go in `_build/npm/node_modules`, so esbuild resolves them with
  `NODE_PATH` and a test reads a file by its package path. A package is
  fetched once for each version.

      iex> Pyro.NPM.dir("solid-js") |> Path.split() |> Enum.take(-3)
      ["npm", "node_modules", "solid-js"]
  """

  require Logger

  # https://registry.npmjs.org/-/npm/v1/keys
  @public_keys %{
    "SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA" => """
    -----BEGIN PUBLIC KEY-----
    MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE1Olb3zMAFFxXKHiIkQO5cJ3Yhl5i
    6UPp+IhuteBJbuHcA5UogKo0EWtlWwW6KSaKoTNEYL7JlCQiVnkhBktUgg==
    -----END PUBLIC KEY-----
    """,
    "SHA256:DhQ8wR5APBvFHLF/+Tc+AYvPOdTpcIDqOhxsBHRwC7U" => """
    -----BEGIN PUBLIC KEY-----
    MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEY6Ya7W++7aUPzvMTrezH6Ycx3c+H
    OKYCcNGybJZSCJq/fd7Qa8uuAKtdIkUQtQiEKERhAmE5lMMJhP8OkDOa2g==
    -----END PUBLIC KEY-----
    """
  }

  @registry "https://registry.npmjs.org"

  @doc """
  The directory of the `node_modules` tree: `PYRO_NPM_DIR`, then
  `config :pyro, :npm_dir`, then `_build/npm/node_modules`.
  """
  def root do
    dir =
      System.get_env("PYRO_NPM_DIR") || Application.get_env(:pyro, :npm_dir) ||
        Path.join([Mix.Project.build_path(), "..", "npm", "node_modules"])

    Path.expand(dir)
  end

  @doc "The directory of an installed package."
  def dir(name), do: Path.join(root(), name)

  @doc "The path of a file in an installed package."
  def path(name, file), do: Path.join(dir(name), file)

  @doc """
  Installs `name` at `version` unless that version is installed. Returns the
  package directory.
  """
  def install!(name, version) do
    dir = dir(name)

    if installed_version(name) == version do
      dir
    else
      tar = fetch!(name, version)
      tmp = Path.join(System.tmp_dir!(), "pyro-npm-#{System.unique_integer([:positive])}")
      File.mkdir_p!(tmp)

      try do
        case :erl_tar.extract({:binary, tar}, [:compressed, cwd: to_charlist(tmp)]) do
          :ok -> :ok
          other -> raise "Pyro.NPM: cannot unpack #{name}@#{version}: #{inspect(other)}"
        end

        # Most tarballs have a `package/` root; a few use the package name.
        [top] = File.ls!(tmp)
        File.rm_rf!(dir)
        File.mkdir_p!(Path.dirname(dir))
        File.cp_r!(Path.join(tmp, top), dir)
      after
        File.rm_rf(tmp)
      end

      Logger.debug("Pyro.NPM: installed #{name}@#{version} in #{dir}")
      dir
    end
  end

  @doc "Installs each `{name, version}` pair. Returns the `node_modules` directory."
  def install_all!(packages) do
    for {name, version} <- packages, do: install!(to_string(name), version)
    root()
  end

  @doc "The installed version of `name`, or `nil`."
  def installed_version(name) do
    with {:ok, json} <- File.read(path(name, "package.json")),
         {:ok, %{"version" => version}} <- Jason.decode(json),
         do: version,
         else: (_ -> nil)
  end

  @doc """
  Downloads the tarball of `name` at `version`. Raises unless the registry
  signature and the integrity hash are valid.
  """
  def fetch!(name, version) do
    start_http!()

    %{
      "_id" => id,
      "dist" => %{"integrity" => integrity, "signatures" => signatures, "tarball" => tarball}
    } = "#{@registry}/#{name}/#{version}" |> get!() |> Jason.decode!()

    %{"keyid" => keyid, "sig" => sig} =
      Enum.find(signatures, &is_map_key(@public_keys, &1["keyid"])) ||
        raise "Pyro.NPM: #{id} has no registry signature"

    [entry] = :public_key.pem_decode(@public_keys[keyid])

    :public_key.verify(
      "#{id}:#{integrity}",
      :sha256,
      Base.decode64!(sig),
      :public_key.pem_entry_decode(entry)
    ) or raise "Pyro.NPM: invalid registry signature for #{id}"

    tar = get!(tarball)
    ["sha512", checksum] = String.split(integrity, "-", parts: 2)

    :crypto.hash(:sha512, tar) == Base.decode64!(checksum) or
      raise "Pyro.NPM: invalid checksum for #{id}"

    tar
  end

  @doc """
  The npm platform name of this machine, such as `linux-x64`. Packages with
  native binaries publish one package for each platform.
  """
  def platform do
    case :os.type() do
      {:win32, _} ->
        "win32-x64"

      {:unix, os} ->
        [arch | _] =
          :erlang.system_info(:system_architecture) |> List.to_string() |> String.split("-")

        case arch do
          a when a in ["amd64", "x86_64"] -> "#{os}-x64"
          "aarch64" -> "#{os}-arm64"
          "arm" when os == :darwin -> "darwin-arm64"
          "arm" <> _ -> "#{os}-arm"
          _ -> raise "Pyro.NPM: no npm platform for #{arch}"
        end
    end
  end

  defp start_http! do
    # A Mix task in a project that does not list these applications runs
    # with them pruned from the code path.
    if Code.ensure_loaded?(Mix) and function_exported?(Mix, :ensure_application!, 1) do
      Enum.each([:inets, :ssl, :public_key], &Mix.ensure_application!/1)
    end

    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    proxy = System.get_env("HTTPS_PROXY") || System.get_env("https_proxy")

    if proxy do
      %{host: host, port: port} = URI.parse(proxy)
      :httpc.set_options([{:https_proxy, {{String.to_charlist(host), port}, []}}])
    end

    :ok
  end

  defp get!(url) do
    opts = [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 3,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]
    ]

    case :httpc.request(:get, {String.to_charlist(url), []}, opts, body_format: :binary) do
      {:ok, {{_, 200, _}, _headers, body}} -> body
      other -> raise "Pyro.NPM: cannot fetch #{url}: #{inspect(other, limit: 5)}"
    end
  end
end
