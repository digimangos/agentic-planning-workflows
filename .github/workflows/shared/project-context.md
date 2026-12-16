---
import-schema:
  mode:
    type: choice
    options: [clarify, plan]
    required: true
permissions:
  contents: read
  issues: read
tools:
  github:
    toolsets: [issues]
jobs:
  agent:
    needs: prepare
    if: needs.prepare.outputs.eligible == 'true'
  prepare:
    runs-on: ubuntu-latest
    permissions:
      issues: write
    outputs:
      eligible: ${{ steps.prepare.outputs.eligible }}
    steps:
      - name: Validate request and ensure backlog labels exist
        id: prepare
        shell: bash
        env:
          GH_TOKEN: ${{ github.token }}
          ISSUE: ${{ inputs.issue_number }}
          REPOSITORIES: ${{ inputs.repositories }}
          WORKFLOW: ${{ github.aw.import-inputs.mode }}
        run: |
          [[ "$ISSUE" =~ ^[1-9][0-9]{0,9}$ ]] || { echo "::error::Invalid issue number"; exit 1; }
          routes="$(jq -ce '
            if type == "array" and length <= 20 and all(.[];
              type == "string" and test("^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9_.-]{0,49}$")
              and (endswith(".") or endswith(".git") | not))
            then map(split("/")[1])
            else error("repositories must be a JSON array of up to 20 owner/repository names")
            end
            | if (map(ascii_downcase) | unique | length) != length
              or any(.[]; ascii_downcase | IN("awaiting-clarification", "ready-for-planning", "ready-for-implementation"))
              then error("Repository names must be distinct and cannot be lifecycle labels") else . end
          ' <<<"$REPOSITORIES")"
          issue="$(gh api "repos/$GITHUB_REPOSITORY/issues/$ISSUE")"
          if ! jq -e --arg mode "$WORKFLOW" --argjson routes "$routes" '
            (.type.name // (if (.title | startswith("[Story] ")) then "Story"
              elif (.title | startswith("[Task] ")) then "Task" else "" end)) as $kind |
            .state == "open" and .pull_request == null and
            (if $mode == "plan" then $kind == "Story" and any(.labels[]; .name == "ready-for-planning")
               and (($routes | length) == 0 or any(.labels[]; (.name | ascii_downcase) as $label |
                 $routes | map(ascii_downcase) | index($label) != null))
             else $kind == "Story" or $kind == "Task" end)
          ' <<<"$issue" >/dev/null; then
            echo "Issue #$ISSUE is not eligible."
            exit 0
          fi
          existing="$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/labels?per_page=100" |
            jq -c '[.[][] | .name | ascii_downcase]')"
          ensure_label() {
            if jq -e --arg label "$1" 'index($label | ascii_downcase) != null' <<<"$existing" >/dev/null; then
              return
            fi
            if ! gh label create "$1" --repo "$GITHUB_REPOSITORY" --color "$2" --description "$3"; then
              gh api "repos/$GITHUB_REPOSITORY/labels/$1" --silent
            fi
          }
          ensure_label awaiting-clarification FBCA04 'Questions must be answered before work can proceed'
          ensure_label ready-for-planning 1D76DB 'Story requirements are ready to break down into tasks'
          ensure_label ready-for-implementation 0E8A16 'Implementation can begin'
          while IFS= read -r label; do
            ensure_label "$label" 5319E7 'Implementation repository'
          done < <(jq -r '.[]' <<<"$routes")
          echo 'eligible=true' >>"$GITHUB_OUTPUT"
pre-agent-steps:
  - name: Fetch configured implementation repositories
    shell: bash
    env:
      REPOSITORIES: ${{ inputs.repositories }}
      SOURCE_TOKEN: ${{ secrets.SOURCE_READ_TOKEN }}
    run: |
      context="$GITHUB_WORKSPACE/.workflow-context"
      mkdir "$context"
      jq -c . <<<"$REPOSITORIES" >"$context/repositories.json"
      export GIT_TERMINAL_PROMPT=0
      while IFS= read -r repository; do
        if [[ -n "$SOURCE_TOKEN" ]]; then
          auth="$(printf 'x-access-token:%s' "$SOURCE_TOKEN" | base64 -w0)"
          echo "::add-mask::$auth"
          GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.https://github.com/.extraheader \
            GIT_CONFIG_VALUE_0="Authorization: Basic $auth" \
            git -c http.followRedirects=false clone --quiet --depth=1 --no-recurse-submodules --template= \
              "https://github.com/$repository.git" "$context/${repository#*/}"
        else
          git -c http.followRedirects=false clone --quiet --depth=1 --no-recurse-submodules --template= \
            "https://github.com/$repository.git" "$context/${repository#*/}"
        fi
      done < <(jq -r '.[]' <<<"$REPOSITORIES")
safe-outputs:
  report-failure-as-issue: false
  allowed-github-references: [repo]
---
