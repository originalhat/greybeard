# Context

Review criteria that are **specific** to the team, company, or repositories. Unlike lenses, these capture local knowledge and conventions.

## Contents

| File | Purpose |
|------|---------|
| `GOTCHYAS.md` | Known pitfalls and traps in the codebase |
| `NITS.md` | Style preferences and minor conventions |
| `REVIEWER-PRIORS.md` | What each repo's human reviewers reliably ask for, cited to the PR; grown by `review --calibrate` |

## Adding Context

Add files here for:
- Repo-specific patterns that reviewers should know
- Team conventions not captured elsewhere
- Historical decisions that affect how code should be written

Anything that names a specific team's code, tickets, or incidents goes in `$GREYBEARD_DATA/overlays/code-review/context/` instead; the review runs every file there too.
