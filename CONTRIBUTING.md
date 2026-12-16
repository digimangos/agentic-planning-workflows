# Contributing

Use the issue templates for a bug or proposal. Don't include real credentials, private repository names or private issue contents. Use a branch and open a pull request.

The Markdown files in `.github/workflows/` are the source for the agentic workflows. Edit those and their shared includes, then regenerate and commit the two `.lock.yml` files. Install [gh-aw](https://github.com/github/gh-aw) v1.2.2, `actionlint`, `shellcheck`, `jq` and Ruby. Run:

```sh
gh aw compile clarify-issues plan-tasks --action-mode action \
  --action-tag 53d0749e19424a918acd82b4d140264ce48f2f14 \
  --actionlint --shellcheck --no-check-update
actionlint .github/workflows/sync-story.yml examples/*.yml
ruby test/workflow_test.rb
```

For changes to permissions, actions or secrets, explain the impact in the pull request. Never pass an organisation-wide write credential as a source-reading token. When testing the full workflow, use a throwaway Story and Task in an eligible consumer repository.
