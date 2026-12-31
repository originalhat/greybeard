# Nightly answer run

1. Greybeard root: the checkout this file is in. `GREYBEARD_DATA` as set, default `~/.greybeard-data`.
2. Repos: every directory under `$GREYBEARD_DATA/output/knowledge-extraction/` that has an `open-questions.md`.
3. Scorecard: add `--scorecard` when today is a Sunday in an even ISO week (`date +%u` is 7 and `date +%V` is even).
4. Run `answer questions for <repos…> --limit 5 [--scorecard]`, following `workflows/knowledge-extraction/ANSWER.md` exactly.

This run is unattended. Don't stop to ask. Never post to a tracker, chat or PR, and never connect to production except through the broker. Keep everything written PHI-free.

End with ANSWER.md's report.
