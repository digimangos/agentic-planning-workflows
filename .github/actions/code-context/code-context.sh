#!/usr/bin/env bash
# Clone the configured repositories, install Graphify into the runner tool cache
# (which gh-aw mounts into the agent sandbox and adds to PATH), and build graphs.
set -euo pipefail

[[ "$CONTEXT_PATH" =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ && "$CONTEXT_PATH" != *..* ]] ||
  { echo "::error::path must be a relative directory inside the workspace"; exit 1; }
context="$GITHUB_WORKSPACE/$CONTEXT_PATH"

repos="$(jq -ce '
  if type == "array" and length <= 20 and all(.[];
    type == "string" and test("^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9_.-]{0,49}$")
    and (endswith(".") or endswith(".git") | not))
  then . else error("repositories must be a JSON array of up to 20 owner/repository names") end
  | if (map(split("/")[1] | ascii_downcase) | unique | length) != length
    then error("Repository names must be distinct ignoring owner and case") else . end
' <<<"$REPOSITORIES")"

mkdir -p "$context"
printf '%s\n' "$repos" >"$context/repositories.json"
export GIT_TERMINAL_PROMPT=0
while IFS= read -r repository; do
  target="$context/${repository#*/}"
  args=(-c http.followRedirects=false -c credential.helper=)
  if [[ -n "$SOURCE_TOKEN" ]]; then
    auth="$(printf 'x-access-token:%s' "$SOURCE_TOKEN" | base64 | tr -d '\n')"
    echo "::add-mask::$auth"
    args+=(-c "http.https://github.com/.extraheader=Authorization: Basic $auth")
  fi
  if ! git "${args[@]}" clone --quiet --depth=1 --no-recurse-submodules --template= \
    "https://github.com/$repository.git" "$target"; then
    echo "::error::Could not clone $repository. Check its name and that the token can read its contents."
    exit 1
  fi
done < <(jq -r '.[]' <<<"$repos")

[[ -n "$GRAPHIFY_VERSION" ]] || exit 0
[[ "$GRAPHIFY_VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] ||
  { echo "::error::graphify-version must be a release number such as 0.9.112"; exit 1; }

# A uv-managed Python keeps Graphify self-contained under the tool cache, so it
# runs inside the agent sandbox regardless of the sandbox image's own Python.
root="$RUNNER_TOOL_CACHE/graphify/$GRAPHIFY_VERSION/x64"
bin="$root/bin"
if [[ ! -x "$bin/graphify" ]]; then
  UV_TOOL_DIR="$root/tools" UV_TOOL_BIN_DIR="$bin" UV_PYTHON_INSTALL_DIR="$root/python" \
    pipx run --spec 'uv==0.8.17' uv tool install --quiet --python-preference only-managed \
    --python 3.12 "graphifyy==$GRAPHIFY_VERSION"
fi
"$bin/graphify" --version
printf '%s\n' "$bin" >>"$GITHUB_PATH"
printf 'graphify-bin=%s\n' "$bin" >>"$GITHUB_OUTPUT"

[[ "$BUILD_GRAPHS" == true ]] || exit 0
while IFS= read -r name; do
  # Code only: tree-sitter parsing, no model calls and no network.
  if ! (cd "$context/$name" && env -u GEMINI_API_KEY -u GOOGLE_API_KEY -u OPENAI_API_KEY \
    -u ANTHROPIC_API_KEY "$bin/graphify" update . >/dev/null); then
    echo "::warning::Could not build a code graph for $name; agents will read its files directly."
  fi
done < <(jq -r '.[] | split("/")[1]' <<<"$repos")
