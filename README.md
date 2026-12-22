# Shared Agentic Workflows

Reusable GitHub Actions workflows that clarify Story and Task issues, break approved Stories into native sub-issues, and mark the Story ready when its open Tasks no longer need clarification. Issues, comments, labels and dependencies stay in the calling repository. Implementation repositories are read-only context.

```mermaid
flowchart LR
    A[Story opened or clarification requested] --> B[Clarify Issues]
    B -->|Questions remain| C[awaiting-clarification]
    C -->|Human replies| B
    B -->|Story clear| D[ready-for-planning]
    D --> E[Plan Tasks]
    E -->|Story-level question| C
    E -->|Native Task sub-issues| F[Sync Story]
    F -->|Task questions remain| G[Clarify each blocked Task]
    G --> F
    F -->|No open Task blockers| H[ready-for-implementation]
```

## Install in a backlog repository

1. Enable Actions. In an organisation backlog, make the GitHub issue types **Story** and **Task** available and set Story on parent issues. In a personal backlog without issue types, start parent issue titles with `[Story] `; generated Tasks use `[Task] `. After planning, generated Tasks get the Task type whenever the owner defines it, even under a `[Story] `-prefixed parent. Use a disposable backlog first.
2. Copy [`clarify-backlog.yml`](examples/clarify-backlog.yml) and [`plan-backlog.yml`](examples/plan-backlog.yml) to the backlog repository's `.github/workflows/`. Keep these filenames: the clarification example dispatches `plan-backlog.yml`. Replace every `REPLACE_WITH_COMMIT_SHA` with the same reviewed commit SHA from this repository.
3. Configure the following Actions secrets and variables **in the caller**. Keep the permissions declared in the examples; the called workflows cannot elevate the caller's `GITHUB_TOKEN` permissions.

| Name | Kind | Purpose |
| --- | --- | --- |
| `COPILOT_GITHUB_TOKEN` | Secret, required | Credential for the [Copilot engine](https://github.github.io/gh-aw/reference/engines/#github-copilot-default). |
| `SOURCE_READ_TOKEN` | Secret, optional | Read-only GitHub token restricted to the configured private implementation repositories (`Contents: read`). Omit for local-only or public-only context. |
| `IMPLEMENTATION_REPOSITORIES` | Variable, optional | JSON array of exact `owner/repository` names, such as `["example/ABC-123","example/service"]`. Omit for a single repository that holds both backlog and code. |
| `TECHNICAL_CONTACT` | Variable, optional | GitHub username, without `@`, for clarification questions that require an architectural decision. |

4. Open a Story or add `awaiting-clarification` to an existing Story or Task. Review the comments, labels and sub-issue links. To rerun planning, use **Plan Backlog → Run workflow** with the Story number; the Story must still be open and labelled `ready-for-planning`.

The workflows create the three lifecycle labels if missing without overwriting existing label settings. With configured implementation repositories, they also create each repository-name label in the **backlog**. Clarification assigns the matching labels to the Story; each planned Task gets one repository label. Only caller-configured repositories can be checked out; an issue or comment cannot add to that list. Names must be unique without the owner prefix, must fit GitHub's 50-character label limit, and cannot collide with lifecycle labels. Configure up to 20 repositories.

**Calling from other repositories:** The workflows are public, so a backlog repository under any owner can call them, subject to its Actions policy allowing public reusable workflows. Pin a reviewed commit SHA in `uses:` and update it deliberately. To run without calling this repository, copy the workflow sources, lock files, shared context and readiness helper from one reviewed commit into the backlog repository, keep the licence, and update the `uses:` paths to the local copies.

## Code context action

[`.github/actions/code-context`](.github/actions/code-context/action.yml) prepares read-only code context for any agent job. It shallow-clones the configured repositories under a workspace directory and writes `repositories.json` beside them. It also installs a pinned [Graphify](https://github.com/Graphify-Labs/graphify) CLI into the runner tool cache and adds it to `PATH`; gh-aw mounts the tool cache into the agent sandbox, so agents can run it there. Each copy then gets an offline code graph in `graphify-out/`, built from tree-sitter parsing with no model calls. Use it from a Copilot cloud agent setup workflow as well, so cloud sessions and these workflows share one definition:

```yaml
- uses: digimangos/agentic-planning-workflows/.github/actions/code-context@<commit-sha>
  with:
    repositories: ${{ vars.IMPLEMENTATION_REPOSITORIES || '[]' }}
    token: ${{ steps.token.outputs.token }}  # optional, for private repositories
    path: .copilot-context
```

Set `graphify-version: ''` to skip Graphify, or `build-graphs: 'false'` to install it without building graphs.

## Limits

- The examples use the calling repository's `GITHUB_TOKEN` for issue writes. GitHub does not start workflows from its label mutations, so the wrapper explicitly dispatches planning and runs the readiness check after clarification and planning.
- Native sub-issues and dependency links are for Tasks in the backlog repository. The readiness check will not promote a Story with an open child awaiting clarification.
- Labels cannot distinguish repositories whose names differ only by case.

See [CONTRIBUTING.md](CONTRIBUTING.md) to change workflow sources, and [SECURITY.md](SECURITY.md) for private reporting. Licensed under [ISC](LICENSE).
