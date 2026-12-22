# Portable AI-tool marketplace

This repository publishes portable skills directly from their canonical
directories. Consumers do not need Nix, Python, or a repository clone.

## Install one skill for all providers

Use the open Agent Skills installer for Antigravity, Claude Code, and Codex:

```sh
npx skills add khaneliman/khanelinix \
  --agent antigravity claude-code codex \
  --skill git-toolkit \
  --global \
  --copy \
  --yes
```

Replace `git-toolkit` with a published skill name from `catalog.json`. Select
skills explicitly. The repository also contains internal or host-bound skills
that the marketplace excludes.

## Install a bundle

Bundles are named skill sets in `catalog.json`. Every member stays an
independent plugin; a bundle is an install preference, not a package. The
validator keeps each command below in sync with the catalog.

With the Agent Skills installer, pass the whole member list to `--skill`. On the
Codex and Claude marketplaces, install each member with the per-plugin commands
from the sections below.

`workflow-core` contains the lifecycle and its direct workflow routes. The
skills call each other by name, so install the full set:

```sh
npx skills add khaneliman/khanelinix \
  --agent antigravity claude-code codex \
  --skill architect arena blast-radius diagnosing-bugs engineering-principles engineering-workflow figure-it-out git-toolkit github-toolkit how interrogate okf-memory planning-with-files program-orchestration recall requirements-interview research show-me-your-work software-engineering tdd technical-writing verification-harness why \
  --global --copy --yes
```

Install a matching domain bundle or standalone domain skill for implementation.
The host-only `ai-session-audit` also supports reflection on a single session.

The domain bundles group standalone skills by work area:

```sh
# ai-tools: AI-tool authoring for skills, MCP servers, and configuration
npx skills add khaneliman/khanelinix \
  --skill ai-tools-architect mcp-builder skill-creator --global --copy --yes

# vcs: Git history, GitHub, and Jujutsu workflows
npx skills add khaneliman/khanelinix \
  --skill git-toolkit github-toolkit jj-toolkit --global --copy --yes

# nix: Nix operations and expression authoring
npx skills add khaneliman/khanelinix \
  --skill nix-toolkit --global --copy --yes

# web: frontend, browser-game, and TypeScript work
npx skills add khaneliman/khanelinix \
  --skill develop-web-game typescript-best-practices \
  --global --copy --yes

# game-development: game runtimes and Blender asset authoring
npx skills add khaneliman/khanelinix \
  --skill bevy-toolkit blender-toolkit develop-web-game \
  --global --copy --yes

# writing: technical prose quality and AI-pattern removal
npx skills add khaneliman/khanelinix \
  --skill technical-writing --global --copy --yes
```

For prose cleanup, request the unslop pass in `technical-writing`. It replaces
the standalone `unslop` plugin. Remove the old plugin from selective installs
after updating `technical-writing`.

## Use upstream frontend design

Install Anthropic's official `frontend-design` plugin alongside the `web`
bundle. This marketplace does not publish a local design fork.

```sh
claude plugin install frontend-design@claude-plugins-official

codex plugin marketplace add anthropics/claude-plugins-official
codex plugin add frontend-design@claude-plugins-official
```

The Nix-managed setup uses one locked `claude-plugins-official` flake input for
both providers. Claude loads the plugin with Home Manager's native
`programs.claude-code.plugins` option. Codex uses that source as a local
marketplace and installs the selected plugin into its native cache during
activation. The managed Codex plugin is re-enabled on activation; change its Nix
declaration to remove it from the managed selection.

Update the shared source with `nix flake update claude-plugins-official`, then
rebuild and activate through the normal configuration workflow. Neither provider
installs the whole upstream catalog. Other Agent Skills-compatible providers can
install the skill from
[Anthropic's upstream skill repository](https://github.com/anthropics/skills/tree/main/skills/frontend-design).

`engineering-workflow` owns the local UI verification and screenshot iteration
method. It calls the installed design skill without duplicating aesthetic
guidance or adding a separate iteration skill.

## Start with the workflow

Install `workflow-core`, then describe the task normally. Agents can select
`engineering-workflow` from Agent Skills metadata for routine code,
configuration, script, dependency, migration, feature, refactor, and bug-fix
work. This automatic activation is best-effort. If an agent misses the route,
say `Use engineering-workflow` explicitly. You do not need to invoke every
downstream skill.

`engineering-workflow` carries implementation through verification, accepted
corrections, and authorized delivery. It selects supporting methods as needed;
phase names are not mandatory checkpoints or a required stack of documents.

Every risk level requires focused verification. Fresh independent review is
required when requested, for high-risk changes, or when correctness or impact
uncertainty remains after investigation. Correction continues while making
progress on accepted blockers; repeated unchanged failures require
investigation.

The workflow honors existing local-commit authority and workspace-only requests.
Local authority does not authorize push, merge, publication, deployment, pull
request creation, or another external write. Missing authority blocks only the
action that needs it, not already-authorized preparation.

Use a direct specialist entry when the task does not need the routine mutation
lifecycle:

| Task                                          | Entry skill              |
| --------------------------------------------- | ------------------------ |
| Explain code without changing it              | `how`                    |
| Research external primary-source facts        | `research`               |
| Investigate rationale or regression history   | `why`                    |
| Resolve an unresolved material product choice | `requirements-interview` |
| Diagnose a general bug without fixing it      | `diagnosing-bugs`        |
| Diagnose or improve measured performance      | `performance-forensics`  |
| Review Git history or a local change stack    | `git-toolkit`            |
| Review GitHub queues, issues, PRs, or checks  | `github-toolkit`         |
| Evaluate architecture without implementation  | `software-engineering`   |
| Run large, cross-cutting, or unattended work  | `figure-it-out`          |
| Compare competing artifacts                   | `arena`                  |
| Run adversarial multi-model review            | `interrogate`            |

An explicit `/architect` request uses the design-led `architect` workflow.
Inside routine mutation work, `engineering-workflow` can call `architect` when
interfaces or state ownership remain uncertain.

## Choose the task shape

For a trivial edit, check the affected result directly. For substantive work,
scale verification and review to risk. Consult the relevant task shape when the
approach, verification target, or completion criteria are unclear.

| Shape         | Required emphasis                                                            |
| ------------- | ---------------------------------------------------------------------------- |
| Bug fix       | Establish the failure, fix the cause, and verify the affected behavior.      |
| Feature       | Read contracts, shape types and placement, then test new and shared paths.   |
| Configuration | Read the owning layer and inherited default, change only the delta, verify.  |
| Refactor      | Find callers, pin behavior, subtract first, and prove behavior parity.       |
| Modernization | Freeze compatibility, migrate in green slices, then remove the legacy path.  |
| Prototype     | State one question, build the smallest probe, and mark throwaway work.       |
| Evaluation    | Fix criteria, compare identical surfaces, and record the reversal condition. |

Investigation is a phase inside each shape. For explanation-only work, use `how`
or `why` directly.

This task-shape taxonomy is adapted from pstack. See the canonical
[attribution and license](../skills/engineering-workflow/references/task-shapes.md#attribution).

## Understand the workflow-core skills

Every `workflow-core` member remains an independent plugin. The bundle combines
lifecycle methods, direct routes, and support utilities.

| Skill                    | Role in the bundle                               |
| ------------------------ | ------------------------------------------------ |
| `engineering-workflow`   | Routine mutation lifecycle and gates             |
| `how`                    | Structure discovery and explanation              |
| `why`                    | Rationale and regression history                 |
| `diagnosing-bugs`        | Exact-symptom reproduction and cause diagnosis   |
| `architect`              | Types, signatures, placement, and implementation |
| `engineering-principles` | Scope, sequence, simplicity, and verification    |
| `blast-radius`           | Reach analysis beyond the diff                   |
| `interrogate`            | Independent multi-model challenge                |
| `arena`                  | Parallel candidate comparison                    |
| `figure-it-out`          | Large, unmatched, or unattended work             |
| `git-toolkit`            | Git history and change stacks                    |
| `github-toolkit`         | GitHub queues, issues, PRs, reviews, and checks  |
| `software-engineering`   | Architecture evaluation and large-change plans   |
| `planning-with-files`    | Persistent transient task state                  |
| `program-orchestration`  | Explicit durable multi-unit control              |
| `show-me-your-work`      | Reviewable decision trails                       |
| `recall`                 | Prior work reconstruction                        |
| `okf-memory`             | Durable project and user knowledge               |
| `requirements-interview` | Bounded material product-choice clarification    |
| `research`               | External primary-source evidence gathering       |
| `tdd`                    | Narrow red-green-refactor implementation method  |
| `verification-harness`   | Reusable verification surface creation and audit |
| `technical-writing`      | Technical writing and prose cleanup              |

Domain skills can own methods across several lifecycle phases. In the `nix`
bundle, `nix-toolkit` owns operational diagnosis and expression authoring.
`diagnosing-bugs` handles general failures inside Ground or as a direct
read-only route. `performance-forensics` remains a standalone domain plugin
because most routine changes do not need profiling or traces.

## Examples

Natural task descriptions can enter the default lifecycle:

```text
Fix the idle scroll drift. Reproduce it first and keep the patch narrow.

Add export support. Shape the data boundary before implementation.

Refactor this parser without changing behavior. Prove caller parity.
```

Use direct wording to select a specialist workflow:

```text
Use how to explain where request validation lives.

Use software-engineering to evaluate this subsystem boundary without edits.

Use figure-it-out for this cross-cutting migration and keep a decision trail.

Use interrogate to challenge this change before it ships.

Use research to verify the external API contract from primary sources.

Use requirements-interview to resolve the remaining product choices.

Use tdd to implement this behavior through a red-green-refactor loop.

Use verification-harness to replace this unreliable manual check.
```

## Invocation modes

Skills activate in two ways:

1. **Automatic (implicit)**: The agent selects the skill automatically from task
   descriptions. Core lifecycle and exploration skills run in this mode.
2. **Manual (explicit-only)**: The agent activates the skill only when you state
   its name directly. This mode saves context token budget on routine prompts.

Canonical skills record cross-provider manual intent in
`metadata.khanelinix-invocation-mode`. User-only skills also carry the native
`disable-model-invocation: true` field for Claude Code and Pi. Codex uses
`agents/openai.yaml`. Validation keeps these controls aligned.

The generic `npx skills` installer, native marketplaces, and Nix-managed
installs use the same canonical skill content. No provider-specific content
generation is required. A host must support its native invocation control to
enforce model hiding; a skill description alone is not that control.

Codex hides additional caller-invoked or owner-routed skills to save standing
context. Other hosts keep them model-visible so lifecycle skills can invoke
them.

### Explicit-only skills

| Skill                   | Purpose                             | Invocation syntax                |
| :---------------------- | :---------------------------------- | :------------------------------- |
| `burn`                  | Quota-aware parallel throughput     | `Use $burn <task>`               |
| `full-send`             | Publish, verify and merge one PR    | `Use $full-send <task>`          |
| `full-stop`             | Publish and stop at merge readiness | `Use $full-stop <task>`          |
| `program-orchestration` | Durable multi-unit program control  | `Use $program-orchestration ...` |
| `show-me-your-work`     | Structured decision log             | `Use $show-me-your-work ...`     |
| `swarm`                 | Parallel independent coverage       | `Use $swarm <task>`              |
| `to-spec`               | Save a durable implementation spec  | `Use $to-spec ...`               |
| `to-tickets`            | Create independent ticket handoffs  | `Use $to-tickets ...`            |

Install either delivery command alongside `workflow-core` with `github-toolkit`
0.3.0 or newer. Both commands authorize publishing the task branch, opening a
PR, and pushing verified fixes. Only `full-send` requests a merge. For a local
change or a private review, use neither command.

For fresh-session implementation, use `requirements-interview` when product
choices need discussion, then explicitly request `to-spec` and `to-tickets`.
Install these two standalone plugins alongside `workflow-core`. Neither runs
automatically or replaces the implementation lifecycle.

By default, artifacts live under `.planning/<feature>/`: `spec.md` and one
`tickets/NN-slug.md` file per ticket. Requested paths and project conventions
win. Start a fresh session with the ticket path and ask `engineering-workflow`
to implement it. Tickets carry source revisions, acceptance checks, blockers,
and write-scope hints. Parallel execution also requires compatible write scopes
or isolated worktrees with an integration owner and order.

Owner-routed tools such as `bevy-toolkit` and `memory-profiler` stay
model-visible on Claude Code and Pi. A selected owner can route them. Codex
hides them from implicit matching.

## Host-only workflow extensions

The portable marketplace excludes `multi-provider-sdlc`. It requires private
provider routes. A host that installs this overlay can activate it when provider
diversity, named-model intent, quota fallback, or route retry matters. The
caller still owns the lifecycle and final judgment.

The marketplace excludes `swarm`. It requires the private worker registry and
host delegation controls. An explicit `swarm this` request partitions
independent coverage slices. The caller keeps integration and final judgment.

The marketplace excludes `burn`. It uses private provider routes and quota
telemetry. Invoke `/burn <task>` or ask to burn available usage before a reset
to fill independent work across subscriptions. The normal task workflow keeps
integration and verification; burn mode prioritizes useful throughput over
forecast-based quota conservation.

The marketplace excludes `ai-session-audit`. It reads T3 Code provider event
logs and labels routes from the private khanelinix model-routing policy.

## Use the Codex marketplace

Current Codex releases require separate marketplace and plugin commands:

```sh
codex plugin marketplace add https://github.com/khaneliman/khanelinix
codex plugin add git-toolkit@khanelinix-ai-tools
```

`codex plugin add https://github.com/khaneliman/khanelinix` is not supported.
The `plugin add` command accepts a plugin name and marketplace name.

## Use the Claude marketplace

```sh
claude plugin marketplace add https://github.com/khaneliman/khanelinix
claude plugin install git-toolkit@khanelinix-ai-tools
```

## Maintain the marketplace

Each published directory under `../skills/<name>/` is both the canonical skill
and its plugin root. Edit skill content there once. The provider manifests sit
beside `SKILL.md` in `.codex-plugin/` and `.claude-plugin/`.

Both marketplace indexes point directly at that canonical directory:

- `.agents/plugins/marketplace.json` is the Codex index.
- `.claude-plugin/marketplace.json` is the Claude Code index.

Codex uses `"skills": "./."`; Claude uses `"skills": "./"`. These paths select
the plugin root without a second content tree. Codex 0.153.2 rejects the bare
`./` path, so do not shorten its configured value. Isolated install/discovery
checks verified the root layout on Codex 0.153.2 and Claude Code 2.1.261.

The clients create their own installation caches. The repository keeps no second
copy of the skill payloads. Local Home Manager installations exclude plugin
manifests so standalone skills keep their existing identity.

`catalog.json` records publication membership, versions, categories, bundles,
and exclusions. Publish or exclude every canonical skill. Keep catalog and
provider metadata consistent when adding or updating a plugin; the validator
checks them without generating files.

## Version published skills

When published content or packaging changes, run `bump` from the repository
root. It raises the version in `catalog.json`, both native plugin manifests, and
the Claude marketplace entry. The Codex marketplace entry has no version field.

```sh
python3 modules/common/ai-tools/marketplace/marketplace.py bump git-toolkit --dry-run
python3 modules/common/ai-tools/marketplace/marketplace.py bump git-toolkit
```

The default is a patch bump. Pass `minor`, `major`, or an explicit newer SemVer
after the skill name to choose a different version. An explicit version must
have higher SemVer precedence; changing only build metadata does not count.

If a version has already been set in the catalog, use `sync` to copy it to the
native manifests and Claude index. With no skill names, it syncs all published
versions. It does not create manifests or change other metadata.

```sh
python3 modules/common/ai-tools/marketplace/marketplace.py sync --dry-run
python3 modules/common/ai-tools/marketplace/marketplace.py sync git-toolkit
```

Both commands validate the proposed repository state before writing. `--dry-run`
reports the target versions and repository-relative files that would change
without writing them. If unrelated metadata or an unselected version is out of
sync, validation fails before any changes are written.

`npx skills update` fetches head content directly. Marketplace consumers use
plugin versions to detect updates. Bundle membership and other catalog metadata
carry no version; consumers pick those up on the next marketplace re-fetch.

Run the read-only validator after a metadata or skill change:

```sh
python3 modules/common/ai-tools/marketplace/marketplace.py --root .
```

The validator checks native source paths, metadata, publication coverage, and
explicit-only controls. It rejects a leftover copied plugin-content tree.

## Check a selective install

Each published plugin declares a small dependency contract in `catalog.json`:
`required` entries are installed sibling routes needed by that skill, while
`optional` entries name integrations that improve coverage but are not required
for installation. The contract is explicit and does not claim to extract every
skill-name mention from prose. Bundles remain install preferences; selecting a
bundle does not add its members' dependency closure automatically.

Check a selection and its transitive required dependencies:

```sh
python3 modules/common/ai-tools/marketplace/marketplace.py \
  --selected engineering-workflow engineering-principles
```

To check an existing installation, pass a skill root whose direct children are
active skill directories containing `SKILL.md`:

```sh
python3 modules/common/ai-tools/marketplace/marketplace.py \
  --selected engineering-workflow \
  --installed-root ~/.agents/skills
```

The inventory scan checks direct children only. Nested archive, backup, and
cache directories are ignored. The command is read-only, never installs missing
skills, and exits nonzero with the missing names.

The supplied flat directory must represent the active inventory. The checker
cannot infer provider enablement or disabled skills. Domain skills selected for
a task and external host tools still need runtime coverage. Dependency checks
validate declared catalog edges, not every route mentioned in skill prose.

Native plugin configuration is documented in the
[OpenAI plugin reference](https://developers.openai.com/plugins/build/plugins)
and
[Claude plugin reference](https://code.claude.com/docs/en/plugins-reference).
