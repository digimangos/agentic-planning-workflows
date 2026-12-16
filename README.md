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

1. Enable Actions. In an organisation backlog, make the GitHub issue types **Story** and **Task** available and set Story on parent issues. In a personal backlog without issue types, start parent issue titles with `[Story] `; generated Tasks use `[Task] `. Use a disposable backlog first.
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

**Private pilot:** This repository's private workflows can be called from eligible private repositories under the same owner after enabling Actions access. A private personal repository cannot be called directly from a different organisation. For a cross-owner pilot, mirror a reviewed version into a private repository owned by the caller's organisation, keeping the licence, and update the `uses:` paths. A public release can be called from other owners subject to their Actions policy.

## Limits

- The examples use the calling repository's `GITHUB_TOKEN` for issue writes. GitHub does not start workflows from its label mutations, so the wrapper explicitly dispatches planning and runs the readiness check after clarification and planning.
- Native sub-issues and dependency links are for Tasks in the backlog repository. The readiness check will not promote a Story with an open child awaiting clarification.
- Labels cannot distinguish repositories whose names differ only by case.

See [CONTRIBUTING.md](CONTRIBUTING.md) to change workflow sources, and [SECURITY.md](SECURITY.md) for private reporting. Licensed under [ISC](LICENSE).
