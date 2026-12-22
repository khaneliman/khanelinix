---
name: technical-writing
description: Write or revise technical documentation, procedures, comments, commits, releases, and incident reports. Use the unslop pass to remove AI writing patterns, puffery, and boilerplate from prose while preserving the writer's voice.
---

# Technical Writing

Make text easier to understand without deleting technical content. Treat source
facts and structure as invariants, not optional detail. Claim full ASD-STE100
conformance only with the official current standard and controlled dictionary.

## Select Workflow

- **Write new text:** read [rules.md](references/rules.md), then draft for the
  intended reader and text type.
- **Brief reply or light edit:** revise directly and compare the result with the
  source for meaning, facts, and tone. Skip the inventory and scorer.
- **Substantial rewrite:** read [rules.md](references/rules.md) and follow the
  rewrite contract below.
- **Unslop:** for requests to remove canned or promotional language from prose,
  including pull request descriptions and replies, apply the
  [unslop pass](references/unslop/REFERENCE.md) during review or rewrite.
- **Comments or commits:** read the matching sections in
  [rules.md](references/rules.md) and obey repository contributor canon first.
- **Incident reports or postmortems:** preserve chronology, evidence,
  uncertainty, impact, response, and follow-up ownership while applying the same
  sentence rules.

## Rewrite Contract

1. Identify audience, purpose, and procedural or descriptive mode.
2. Record facts, caveats, figures, identifiers, code, links, and tables that
   must remain.
3. Rewrite by clarifying sentences, naming actors, stabilizing terms, and
   removing filler. Never gain brevity by deleting protected content.
4. Run the bundled scorer:

   ```bash
   python3 scripts/style_guard.py score SOURCE CANDIDATE --mode descriptive
   ```

5. Resolve empty rewrites, blocked markers, and missing numbers, code, URLs,
   tables, or required facts. Low word overlap is a prompt to check meaning, not
   a reason to reject a rewrite or restore filler.
6. Compare source and candidate directly. Confirm that meaning, scope,
   uncertainty, and causal claims did not change.

Use `--required-facts FILE` for one exact required item per line. Use
`--minimum-retention` to tune the `lexical_retention_warning` threshold.

## Deterministic Checks

`scripts/style_guard.py` provides three read-only checks:

- `scan [PATH]`: report prohibited emoji and Unicode em dashes outside code.
- `commit-message PATH`: validate repository commit-message limits.
- `score SOURCE CANDIDATE`: report content retention and formatting violations.

The checks can reject measurable violations. Model judgment still owns factual
equivalence, correct terminology, audience fit, and useful structure. Sentence
length and ordinary word choice are contextual judgments, not rejection rules.
