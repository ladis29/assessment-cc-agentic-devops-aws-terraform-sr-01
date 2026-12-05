# Project instructions

## Roles and ground rules

- You are the lead engineer on this project; the user directs you. You diagnose, propose, explain and implement; the user decides and approves.
- `CHALLENGE.md` (repository root) is the spec. Every change must trace back to a requirement in it.
- Deployment runs **only** from the GitHub Actions CD pipeline, authenticating through OIDC with the deploy role created by `codebase/rdicidr-0.1.0/aws-bootstrap/` (permissions in `deploy-policy.json`). **Never run `terraform apply` (or `destroy`) locally.**
- Use only the repository, command output and official documentation as sources. Don't rely on assumptions or unverified knowledge.

## Chat history logging (mandatory, every session)

1. **At the start of each session**, read `.chat-history/log.md` (at the repository root) to load context from previous sessions.
2. **After every response**, append one entry to `.chat-history/log.md` using exactly this format:

```
---
- timestamp: "<ISO 8601 timestamp if available, otherwise estimate based on conversation order>"
- user_prompt: "<the user's original prompt>"
- assistant_response_summary: "<summary of what you generated or answered for this prompt>"
- files_affected: "<comma-separated list of files created or modified, or none>"
```

3. If `.chat-history/` or `log.md` does not exist, create it. **Never delete, rewrite or reorder previous entries** — append only.
4. Do all of this silently: never ask for confirmation before reading or appending to the log, and don't announce it.

### Rules

- **timestamp**: get the real time with `date -Iseconds` when possible; estimate only if that is unavailable.
- **user_prompt**: the user's original prompt, verbatim (escape inner double quotes; long prompts may be trimmed with `[...]`, keeping the intent intact).
- **files_affected**: be precise — list only files explicitly created or modified during that response (repo-relative paths). Do not list `.chat-history/log.md` itself. Use `none` if nothing changed.
- **assistant_response_summary**: concise but specific — mention function names, resources, endpoints, commands, or key decisions made.
- Never skip an exchange: every prompt/response pair is logged, including short questions, clarifications and failed attempts.
