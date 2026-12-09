# Sourced by the deps tasks (not a task: mise runs only executable files).
#
# The projects of the workspace: each `mix.exs` one level down (the
# packages) or in `demos/*`, and each `package.json` beside one or in its
# `assets`. `dist/` is generated, so it is not a project; `deps/`,
# `node_modules/` and test fixtures are deeper than the patterns look.

root="${MISE_PROJECT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
cd "$root" || exit 1
shopt -s nullglob

mix_projects=()
for f in */mix.exs demos/*/mix.exs; do
  dir=${f%/mix.exs}
  [[ $dir == dist ]] || mix_projects+=("$dir")
done

npm_projects=()
for f in */package.json */assets/package.json demos/*/package.json demos/*/assets/package.json; do
  dir=${f%/package.json}
  [[ $dir == dist || $dir == dist/* ]] || npm_projects+=("$dir")
done

if [[ -t 1 ]]; then
  bold=$'\e[1m'
  reset=$'\e[0m'
else
  bold=''
  reset=''
fi
