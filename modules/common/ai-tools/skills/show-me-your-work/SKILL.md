---
name: show-me-your-work
description: Append a structured TSV decision log only when the user names show-me-your-work. The calling workflow decides what merits a record.
disable-model-invocation: true
metadata:
  khanelinix-invocation-mode: user-only
---

# Show Me Your Work

Use this format instead of a second copy of the caller's decision trail.
Link the log from existing task notes. Keep it local unless the user or
repository requires a committed record and commit authority exists.

## Log Format

A single TSV file with one row per decision point or checkpoint:

- **ts**: ISO 8601 timestamp.
- **phase**: Active workstream or phase name.
- **decision**: One-line summary of what was chosen or executed.
- **why**: Direct reason explaining the choice or tradeoff.
- **evidence**: File path, commit SHA, PR number, test output, or artifact path.
- **result**: Outcome state (`tests green`, `reverted`, `verified`, `open`).

Header template:
[decision-log-template.tsv](references/decision-log-template.tsv).

## Usage

Log rows using [scripts/log.sh](scripts/log.sh):

```bash
scripts/log.sh <logfile> <phase> <decision> <why> <evidence> <result>
```

Helper automatically stamps ISO timestamps, creates headers, escapes spreadsheet
formula triggers, and strips raw control characters.

## Guidelines

- **Append-only**: Superseded decisions get a new row; never overwrite prior
  history.
- **Location**: Keep local at `decisions.tsv` or `.audit/<task-slug>.tsv`.
- **Audit**: Verify log entries against actual transcript actions before
  presenting completion.
