# Design Audit

Scans a frontend repository for design consistency and produces a living design specification: the tokens, patterns, and conventions the app actually uses, and where it drifts from them.

```
design audit <repo-name>
catch up design for <repo-name>
```

## How it works

1. **Inventory** every design metric in the source: colors, typography, spacing, layout, components
2. **Screenshot** pages at mobile, tablet, and desktop widths in bb's headless browser
3. **Analyze** the inventory and screenshots against the design lenses (color, typography, spacing, layout, components)
4. **Synthesize** the design spec

`catch up` audits only what changed since the last audited commit.

## Output

In `$GREYBEARD_DATA/output/design-audit/{repo}/`:

- `design-spec.md`: the living specification. The [code review](../code-review/) `Design Consistency` lens checks PRs against it.
- `findings.md`: inconsistencies ranked by severity
- `inventory.md`: raw design metrics extracted from the source

Full agent instructions: [`AGENTS.md`](AGENTS.md).
