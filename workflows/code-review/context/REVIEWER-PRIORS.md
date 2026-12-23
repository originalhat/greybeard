# Reviewer Priors

What the humans who review these repos reliably ask for, taken from their review comments on merged PRs. Grown by `review --calibrate`; each entry cites the PR it came from. A prior is a team convention, not a defect: raise it as a nit unless a lens gives it a consequence.

When a diff matches a prior, the finding names it (`REVIEWER-PRIORS: adapter owns budgets`) so the author sees the convention rather than an opinion.

A team's priors cite its own PRs and reviewers, so they live in `$GREYBEARD_DATA/overlays/code-review/context/`, one file per team, which the review reads alongside this one. This file holds the format and any priors that apply to every repo.

## Entry format

```markdown
## {repo}

### {short name of the convention}
{One or two sentences: what the reviewers ask for, stated as a rule.} ({PR}, {who asked, by role}: {what it was about}.)
```
