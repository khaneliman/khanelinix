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
- **Rewrite existing text:** read [rules.md](references/rules.md), inventory
  protected content, rewrite, then score source against candidate.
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

5. Treat lexical retention as a measurable rewrite gate, not proof of fact
   retention. Resolve every missing number, code span, URL, table, or required
   fact.
6. Compare source and candidate directly. Confirm that meaning, scope,
   uncertainty, and causal claims did not change.

Use `--required-facts FILE` for one exact required item per line. Use
`--minimum-retention` only to tune the lexical warning threshold.

## Deterministic Checks

`scripts/style_guard.py` provides three read-only checks:

- `scan [PATH]`: report prohibited emoji and Unicode em dashes outside code.
- `commit-message PATH`: validate repository commit-message limits.
- `score SOURCE CANDIDATE`: report content retention and formatting violations.

The checks can reject measurable violations. Model judgment still owns factual
equivalence, correct terminology, audience fit, and useful structure. Sentence
length and ordinary word choice are contextual judgments, not rejection rules.
