# Weekly catch-up

Catch up knowledge for every repo under `$GREYBEARD_DATA/output/knowledge-extraction/` that has an `.extraction-state.json`, using `workflows/knowledge-extraction/AGENTS.md` ("Incremental Extraction (Catch-Up)").

1. For each repo, `git fetch origin` in `$GREYBEARD_DATA/sources/<repo>` (fetch only; never pull, reset, stash or clean those checkouts). List the commits from `last_extracted_sha` to `origin/main`. Skip a repo with none.
2. Work one repo at a time. Within a repo, split the changed files by domain and use one subagent per affected domain, then merge their results into the domain records, `ubiquitous-language.md`, `open-questions.md` and `.extraction-state.json`. Subagents write files but never commit.
3. Commit each repo separately, by path only: `bash scripts/commit-data.sh "knowledge-extraction: catch up <repo> (<old sha>..<new sha>)" <paths>`.
4. Record the quality scores of each repo caught up: `python3 workflows/knowledge-extraction/scripts/knowledge.py quality --repo <repo> --record`, and commit `output/knowledge-extraction/quality.jsonl`.

This run is unattended. Don't stop to ask. New SME questions go in `open-questions.md`. Keep everything PHI-free.

End with a short summary per repo: commit range and count, domains updated, new rules, rules found stale or wrong, new open questions (High and Critical by title), and the quality scores before and after. Name who made each change next to it, using the commit author (`git log --format=%an`); PRs are squash-merged, so the committer is the forge. When the author is a bot account, name the person who merged the PR (`gh pr view <n> --json mergedBy`). Use people's names, not handles. Names go only in this summary, never in the records.
