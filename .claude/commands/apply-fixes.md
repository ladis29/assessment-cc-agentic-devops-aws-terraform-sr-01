---
description: Apply every fix from the latest diagnosis on a bugfix/ branch from devel, validate it, open the PR into devel and iterate until the CI is green
argument-hint: <ci|infra> [extra instructions]
---

Apply corrections autonomously, end to end. Scope and extra instructions: $ARGUMENTS

Use only the repository, command output and official documentation.

1. **Source of truth.** The latest diagnosis in this conversation: a `ci-doctor` report (scope `ci`), a `tf-reviewer` report (scope `infra`), or a failed run's log. If there is none, run the matching agent first.
2. **Propose before changing.** List every defect with its proposed fix: observation -> root cause -> why the fix works. Then continue without waiting.
3. **Branch.** Run `git fetch origin` and create `bugfix/<short-name>` from `origin/devel`, unless the extra instructions say to keep working on the current PR branch. Never commit to `main`, `devel` or `stage`. Never fix on the branch of a PR that shows the failing pipeline: that PR is the evidence of the failure and must stay red; close it unmerged with a link to the new PR.
4. **One commit per defect.** The commit body carries the observation, the root cause and why the fix works. Stage files explicitly and never use `git add -A`. Never stage `.chat-history/`, `CHALLENGE.md` or `DEFECTS.md`.
5. **Validate locally before pushing.**
   - `ci`: from `codebase/rdicidr-0.1.0`, with every env var the workflow sets passed as `-e NAME=value`:

     ```bash
     docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
       -v "$PWD":/app -w /app node:$(cat .nvmrc) \
       bash -c 'npm install --no-audit --no-fund && npm run lint && CI=true npm run test && npm run build'
     ```

   - `infra`: `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`, then remove `.terraform/` and `.terraform.lock.hcl` unless they are meant to be committed. Then `docker build --platform linux/amd64`, run the image and `curl` `/health` and `/`.
6. **Defect report.** Add or update `DEFECTS.md` at the root of the main working folder (the one holding `CHALLENGE.md` and `.chat-history/`, never a git worktree). It is listed in `.gitignore`: never stage or commit it; it ships only in the submission zip. Keep the sections already there and add or replace only the one for this scope: `## CI` for `ci`; `## Image` and `## Terraform` for `infra`; for a failure found during a deploy, add it under `## Deploy`. Each section starts with a table of the problems the defects cause, linking every defect behind each problem (`Problem | Defects`). Then one entry per defect:

   ```markdown
   ### C3 - eslint-plugin-prettier is not installed
   - **Where:** `codebase/rdicidr-0.1.0/package.json`
   - **Problem it causes:** lint and build cannot start (`<literal error line>`)
   - **Root cause:** ...
   - **Fix:** ... (commit `<subject>`)
   - **Validated by:** local repro in node:15.5.1 / CI run / terraform validate / curl
   - **Linked to:** C4 (hidden behind it)
   ```

   Use only facts already verified in this conversation, and name each fix by its commit subject.
7. **Pull request.** Push, open a PR into `devel` (or update the current one) and watch the CI (`gh run watch`). If a job fails, run `ci-doctor` on that run, apply its fix as one more commit and push. Repeat at most 5 times, then stop and report.
8. **Never merge.** Merging is the user's decision. Finish with the PR link, the commit list and the check status.
