# Validate

QA done the way a curious human tester would do it. First check that the change does what it claims for a real user, then explore at and around it for what nobody specified: odd inputs, impatient clicks, interrupted state changes, other roles, and the other places the change's data turns up.

`review` reads the code. `validate` uses the running software.

```
validate <ticket | github PR URL | branch in repo | freeform> [--check-only] [--rounds N] [--url <base-url>]
validate --stack <top-branch> in <repo>
validate <epic | ticket | PR | branch in repo> --breadth [N]
```

## How it works

1. **Pick the interface.** A browser for UI changes, HTTP for APIs, a local console for jobs and model rules.
2. **Map the change.** Where users meet it, the things it creates and changes, their states, everywhere its data shows up, what it depends on, and the rules it must never break. Recorded [domain knowledge](../knowledge-extraction/) becomes extra oracles and charters.
3. **Check** each stated criterion as real use, looking where the user would look next.
4. **Explore** in rounds: a fresh session runs the top charters, then a debrief follows up on bugs and odd leads and reorders the backlog.
5. **Stop** when the backlog is empty, a round finds nothing new, or the round cap hits.
6. **Confirm.** Every finding is replayed before it is reported.

The report ranks bugs by user impact with repro steps, lists questions for the author, and shows what was covered.

## Options

| Flag | Effect |
|------|--------|
| `--check-only` | Check the stated criteria and skip exploration |
| `--rounds N` | Exploration round cap (default 4) |
| `--url <base-url>` | Test against a non-production environment instead of a local one |
| `--stack <top-branch>` | Validate a stack of branches once, tagging each bug with the branch that introduced it |
| `--breadth [N]` | For an epic or a large feature: split the change into areas (up to N, or as many as the change needs when N is left off) (an end-to-end user journey first, else a ticket, a surface, or a risk across them), validate each in its own bb thread at the same time against the whole change, give every seam between parts an owner, and finish with an integration round where two areas meet. `--rounds` applies to each area |

## What's inside

- [`PERSONA.md`](PERSONA.md): the tester's mindset, how they observe, and how they decide something is wrong
- [`lenses/`](lenses/): where to look and what to try (inputs, counts and position, CRUD, states, timing, following the data, the ecosystem, roles, navigation, small screens)
- [`context/`](context/): per-app launch steps, logins, seed data, and known quirks

Never touches production, never modifies code, never commits to the repo under test. Runs land in `$GREYBEARD_DATA/output/validate/{repo}/{run}/`.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
