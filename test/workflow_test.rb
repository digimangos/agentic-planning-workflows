require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "yaml"

ROOT = File.expand_path("..", __dir__)
REPO_URL = "https://api.github.com/repos/example/backlog"
CLARIFY = YAML.load_file("#{ROOT}/.github/workflows/clarify-issues.lock.yml")
PLAN = YAML.load_file("#{ROOT}/.github/workflows/plan-tasks.lock.yml")
SYNC = YAML.load_file("#{ROOT}/.github/workflows/sync-story.yml")

def step(workflow, job, name)
  workflow.fetch("jobs").fetch(job).fetch("steps").find { |item| item["name"] == name }.fetch("run")
end

def check(condition, message)
  abort(message) unless condition
end

def run(script, issue:, children: [], existing: [], routes: [], mode: "clarify", after_planning: true, output: [], reject_type: false)
  Dir.mktmpdir do |dir|
    File.write("#{dir}/gh", <<~BASH)
      #!/usr/bin/env bash
      case "$*" in
        'api --paginate --slurp '*'/labels?per_page=100') printf '%s\\n' "$EXISTING" ;;
        'api --paginate --slurp '*'/sub_issues?per_page=100') printf '%s\\n' "$CHILDREN" ;;
        'api -X PATCH '*)
          printf '%s\\n' "$*" >>"$CALLS"
          if [[ "$REJECT_TYPE" == true ]]; then echo 'HTTP 422: type not found' >&2; exit 1; fi ;;
        'label create '*) printf '%s\\n' "$*" >>"$CALLS" ;;
        'api '*'/issues/5/labels'*)
          printf '%s\\n' "$*" >>"$CALLS"
          if [[ "$*" == *'--input -'* ]]; then cat >>"$CALLS"; fi ;;
        'api '*'/issues/5') printf '%s\\n' "$FIXTURE" ;;
        *) echo "Unexpected gh call: $*" >&2; exit 1 ;;
      esac
    BASH
    File.chmod(0o755, "#{dir}/gh")
    File.write("#{dir}/agent_output.json", JSON.generate(items: output))
    env = {
      "PATH" => "#{dir}:#{ENV.fetch("PATH")}",
      "ISSUE" => "5", "GITHUB_REPOSITORY" => "example/backlog", "GITHUB_API_URL" => "https://api.github.com",
      "REPOSITORIES" => JSON.generate(routes), "WORKFLOW" => mode, "AFTER_PLANNING" => after_planning.to_s,
      "CALLS" => "#{dir}/calls", "GITHUB_OUTPUT" => "#{dir}/output", "GH_AW_AGENT_OUTPUT" => "#{dir}/agent_output.json",
      "FIXTURE" => JSON.generate(issue), "CHILDREN" => JSON.generate(children), "EXISTING" => JSON.generate([existing]),
      "REJECT_TYPE" => reject_type.to_s
    }
    _, stderr, status = Open3.capture3(env, "bash", "-eo", "pipefail", "-c", script)
    calls = File.exist?(env["CALLS"]) ? File.read(env["CALLS"]) : ""
    eligible = File.exist?(env["GITHUB_OUTPUT"])
    [status.success?, calls, eligible, stderr]
  end
end

check(CLARIFY.fetch(true).key?("workflow_call") && PLAN.fetch(true).key?("workflow_call"), "Locks must be callable")

story = { number: 5, state: "open", type: { name: "Story" }, labels: [], repository_url: REPO_URL }
prepare = step(CLARIFY, "prepare", "Validate request and ensure backlog labels exist")
ok, calls, eligible, error = run(prepare, issue: story, existing: [{ name: "ready-for-planning" }], routes: ["example/ABC-123"])
check(ok && eligible, "Eligible Story refused: #{error}")
check(calls.include?("label create ABC-123 ") && calls.include?("label create awaiting-clarification ") &&
      calls.include?("label create ready-for-implementation "), "Missing labels were not created")
check(!calls.include?("label create ready-for-planning "), "An existing label was overwritten")

ok, calls, = run(prepare, issue: story, routes: ["example/XYZ", "another/xyz"])
check(!ok && calls.empty?, "Ambiguous routing must fail before label creation")

planning = step(PLAN, "prepare", "Validate request and ensure backlog labels exist")
approved = story.merge(labels: [{ name: "ready-for-planning" }])
ok, calls, eligible, = run(planning, issue: approved, mode: "plan", routes: ["example/ABC-123"])
check(ok && calls.empty? && !eligible, "Planning must not touch an unrouted Story")
ok, _, eligible, = run(planning, issue: approved.merge(labels: approved[:labels] + [{ name: "abc-123" }]),
                      mode: "plan", routes: ["example/ABC-123"])
check(ok && eligible, "An existing case-insensitive routing label should permit planning")

route = step(CLARIFY, "route_story", "Apply validated repository labels")
ok, calls, = run(route, issue: story, routes: ["example/ABC-123"],
                 output: [{ type: "route_story", repositories: '["example/ABC-123"]' }])
check(ok && calls.include?('"ABC-123"'), "Configured repository was not routed")
ok, calls, = run(route, issue: story, routes: ["example/ABC-123"],
                 output: [{ type: "route_story", repositories: '["another/ABC-123"]' }])
check(!ok && calls.empty?, "An unconfigured repository was routed")

sync = step(SYNC, "sync", "Reconcile the Story and its sub-issues")
task = { number: 6, state: "open", title: "[Task] Change the display", repository_url: REPO_URL, labels: [] }
blocked = task.merge(labels: [{ name: "awaiting-clarification" }])
ok, calls, = run(sync, issue: story, children: [[task], [blocked.merge(number: 7)]])
check(ok && calls.include?("/6 -f type=Task") && !calls.include?("ready-for-implementation"),
      "An open blocker on a later page must prevent promotion")
ok, calls, = run(sync, issue: story, children: [[task, blocked.merge(number: 7, state: "closed")]])
check(ok && calls.include?("ready-for-implementation"), "A closed Task must not block promotion")
prefixed = story.merge(type: nil, title: "[Story] Improve display")
ok, calls, = run(sync, issue: prefixed, children: [[task]])
check(ok && calls.include?("/6 -f type=Task") && calls.include?("ready-for-implementation"),
      "Tasks under a prefixed Story should get the Task type where the owner defines one")
ok, calls, = run(sync, issue: prefixed, children: [[task, task.merge(number: 8)]], reject_type: true)
check(ok && calls.scan("-f type=Task").length == 1 && calls.include?("ready-for-implementation"),
      "A backlog without a Task type should stop trying and still promote the Story")

def check_skills(workflow, mode, installed)
  Dir.mktmpdir do |dir|
    installed.each do |path|
      FileUtils.mkdir_p(File.join(dir, path))
      File.write(File.join(dir, path, "SKILL.md"), "")
    end
    out, status = Open3.capture2e({ "GITHUB_WORKSPACE" => dir, "GITHUB_REPOSITORY" => "example/backlog", "WORKFLOW" => mode },
                                  "bash", "-c", step(workflow, "agent", "Check required skills"))
    [status.success?, out]
  end
end

ok, out = check_skills(CLARIFY, "clarify", [])
check(!ok && out.include?("github-issue-clarification") && out.include?("apm install"),
      "Clarification must fail with install guidance when its skill is missing")
ok, = check_skills(CLARIFY, "clarify", [".agents/skills/github-issue-clarification"])
check(ok, "Clarification should accept a skill deployed by APM")
ok, out = check_skills(PLAN, "plan", [".github/skills/github-backlog-planning"])
check(!ok && out.include?("repository-understanding-and-adrs") && !out.include?("github-backlog-planning "),
      "Planning must name only the missing skill")
ok, = check_skills(PLAN, "plan", %w[.agents/skills/github-backlog-planning .github/skills/repository-understanding-and-adrs])
check(ok, "Planning should accept skills in either Copilot skills directory")
ok, = check_skills(CLARIFY, "clarify", [".claude/skills/github-issue-clarification"])
check(!ok, "Skills only visible to Claude must not satisfy the Copilot workflows")

puts "Workflow contract checks passed"
