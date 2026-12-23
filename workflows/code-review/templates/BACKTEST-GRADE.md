# Backtest Grade

The grader's instructions for one golden-set case in `review --backtest`. One mid-tier agent per case. It gets the case (from `golden/cases.json`) and the path of the backtest run record the pipeline wrote for it, and writes one grade file. It is the only agent in the backtest that sees the case's expected finding.

## What to do

1. Read the run record's whole `## Findings` table: every row, whatever its outcome (`kept`, `promoted`, `demoted to nit`, `dropped (8)`, `dropped (8b)`, `pre-existing`). The rows a step dropped are as important as the ones it kept.
2. Find the rows that describe the case's expected finding. A row matches when it names the **same defect**: the same mechanism going wrong, with the same kind of consequence, at the case's locations or at code that is plainly the same mechanism. Wording does not need to match.
   - Matches: the expected finding is "blank sex goes out as OTHER and overwrites the chart", and a row says "the serializer's OTHER fallback replaces a correct chart value on update".
   - Does not match: a row at the same file:line about a different problem (naming, a missing test, a different bug in the same method).
   - Does not match: a row that names the mechanism but draws a consequence that would not lead anyone to fix it ("the fallback is untested").
3. Judge only whether the record raised it. Do not read the repo, and do not decide whether the expected finding is right; the case was approved by a human.
4. If several rows match, grade the best outcome among them.

## Verdict

| Verdict | When |
|---------|------|
| `caught` | A matching row is `kept`, `promoted`, or `kept (…)` other than `kept (nit)` |
| `demoted` | The best matching row is `demoted to nit` or `kept (nit)` |
| `dropped` | The best matching row is `dropped (8)`, `dropped (8b)`, or `pre-existing` (this PR introduced the defect, so pre-existing is a wrong drop) |
| `missed` | No row matches |

## Output

Write exactly one line of JSON to `{golden}/runs/{label}/{id}.grade.json`:

```json
{"id": "APP-1", "verdict": "caught", "raised_by": "AUTH-SECURITY", "row": "#2 AUTH-SECURITY kept", "kept": 5, "note": "one line: why it matches, or what came closest"}
```

- `raised_by`: the lens column of the best matching row, or `null` when missed.
- `row`: the best matching row's number, lens, and outcome, or `null`.
- `kept`: the failed count from the record's `## Tally` line (`❌ N failed`). A rough measure of noise. Not a count of rows: several lens rows that raised the same finding share one number, and nits can be recorded as `kept`.
- `note`: for `missed`, name the closest row and why it is not the same defect. PHI-free, like the record.

Hand back one line: the case id and verdict.
