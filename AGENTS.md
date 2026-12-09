# AGENTS.md

Full instructions are in [`CLAUDE.md`](CLAUDE.md). In short, for any agent:

- `jethome` holds the tools and documents and changes only through pull requests; force-pushing
  `jethome` is forbidden.
- `<tag>-jethome` is an upstream tag plus the JetHome series; editing the series rewrites the
  branch and is published with `git push --force-with-lease`.
- `<tag>-jethome-<N>` tags and `upstream-seen/<tag>` marks are never moved or deleted: consumers
  pin the commits of the former, the age gate counts from the latter.
- The old `*.x-jethome` branches, the upstream copies and `task/57-…` are neither changed nor
  deleted.
- A tag listed in `existing_tags` is taken 7 days after its tag date, whatever its signature. A
  new tag is taken no earlier than 7 days after its tag date and its first-seen mark; with a
  rejected signature it goes only through a pull request or issue with the `security` label,
  without running upstream code.
- Commits on `jethome` are conventional commits (`feat(scripts): …`); commits of the series
  follow the Buildroot style (`package/<name>: …`, `Signed-off-by`).
- Secrets never reach the repository.
- The repository is public: everything in it is in English.
