# Ask

## Purpose

Answer a question about how the team's apps work from the recorded domain knowledge, so that every claim can be checked. The answer is short. A wrong or unsupported claim is worse than "the records don't say".

## Inputs

- The question.
- `in <repo>`, optional. Without it, search every repo. `$GREYBEARD_DATA/overlays/repos.md`, when present, maps shorthands and app names to repos.
- `--record`, optional. Add the question to the repo's open questions if it stays unanswered.

## Outputs

An answer in chat, in the format below. No files, except the one entry `--record` adds.

Read-only otherwise. The only other writes are the index rebuilding itself under `$GREYBEARD_DATA/index/` (the shell needs write access there) and `git fetch` in a source checkout. Never pull, reset, stash, switch branches or edit a checkout. Never query production or a tracker for an answer.

## Components

`${GREYBEARD_ROOT}/workflows/knowledge-extraction/scripts/knowledge.py` is the index over the records. Below it is `knowledge.py`.

| Command | Gives |
|---------|-------|
| `term <word>` | The glossary entry, and related terms in every repo |
| `search "<words>" [--repo r] [--kind rule\|question\|term\|section\|runbook] [--limit 10]` | Hit lines |
| `get <id> [--json]` | The full entry. `--json` adds its code anchors |
| `file <repo> <path>...` | What is recorded for those files, commits since extraction, stale symbols |
| `questions --repo r [--domain d]` | A repo's questions |

A hit line is `id, kind, status or confidence, path:line, title`, tab separated. Paths are relative to `$GREYBEARD_DATA`.

## Execution

1. **Terms.** Pull the two to four key nouns and verbs out of the question. Run `knowledge.py term` on each noun. The glossary often has another name for what the user said: use its names and aliases in the searches.
2. **Search.** Run 2 to 4 searches with different wording: the user's words, the glossary's words, and the likely rule ("who may X", "when does X end"). A few content words work better than a sentence. Use `--kind question` once when the question is about intent, risk or something undecided. Add `--repo` when one was named.
3. **Read.** `get` the strongest hits, usually two to six. Read the whole entry, including its watch-outs and later update notes: an update can reverse the first paragraph. A title is not evidence. Never cite an entry you haven't read.
4. **Weigh.** Keep only what answers this question.
   - A retired rule (`removed`, `superseded`, `retired`, `deprecated`) is history. Don't state it as current.
   - `LOW` or `MEDIUM` confidence: say so in the answer's wording, not only in the citation.
   - An open question is not a fact about intent. It can still record what the code does.
   - An answered question marked unreviewed: say it hasn't been reviewed.
   - When two entries disagree, say so and check the code (step 6).
5. **Freshness.** For each repo you cite, run `git -C "$GREYBEARD_DATA/sources/<repo>" fetch -q origin` once. If it fails or there is no checkout, carry on and say so. Then run `knowledge.py file <repo> <paths>` with the anchor paths of the entries you cite (from `get --json`, without the `#symbol`). When a cited file has commits since extraction, or a symbol is stale, check the claim against `origin/main` before you keep it.
6. **Code, only when the records don't settle it.** Search and read at `origin/main`, never the working tree:
   ```bash
   git -C "$GREYBEARD_DATA/sources/<repo>" grep -n "<word>" origin/main -- <path>
   git -C "$GREYBEARD_DATA/sources/<repo>" show origin/main:<path>
   ```
   For a "why" or "who decided" question, `git log origin/main -- <path>` and `git show <sha>` also count. Cite the commit and label it `from git history, not the records`. A commit's author is not proof of who decided.
   Cite `<repo>/<path>:<line>` and say plainly that this part comes from code, not the records. Code shows what happens, not why or what was meant. If neither settles it, say what is missing and who could answer.
7. **Answer** in the format below.
8. **Record** (only with `--record`).

## Answer format

```
<The answer, in two to five sentences. Yes or no first when it was asked that way.>

- <claim> — <id> (<HIGH|MEDIUM|LOW|open|answered>), <path:line>
- <claim> — <id>, <path:line>
- <claim> — from code, not the records: <repo>/<path>:<line> at origin/main

Open questions: <id, what it leaves open, path:line>
Freshness: <which cited files changed since extraction, and whether the claim still holds>
```

- Every claim in the answer has a citation below it. Drop what you can't cite.
- Terms and sections have no confidence. Leave the brackets off.
- Copy IDs and `path:line` from the tool output. Never write them from memory.
- Keep `Open questions` and `Freshness` only when they apply. Only open questions that would change or limit this answer belong there.
- Add nothing after those lines: no summary, no offers.
- The records hold no PHI. Don't repeat names or identifiers of real people from the user's question.

## Record

Only when the records and the code together leave the question, or a real part of it, unanswered.

1. Pick the repo the question is about. If you can't tell, ask.
2. Look for an open question that already covers it (`knowledge.py search "<words>" --repo <repo> --kind question`). If there is one, name it and stop.
3. Check `git -C "$GREYBEARD_DATA" status --porcelain -- output/knowledge-extraction/<repo>/open-questions.md`. If it has uncommitted changes, another run is editing it: don't write. Show the drafted entry and say why.
4. Read the newest entries in that file and copy their layout exactly: heading level, ID shape, fields and subsections. Files differ, so don't use a layout from another repo.
5. The ID is the highest number already used for that prefix, plus one. Use the domain's prefix where the file has one per domain.
6. Put it where the file keeps open questions: under its priority heading if the file groups by priority, otherwise after the newest entry. Never under an answered or change-log heading. Leave summaries and totals alone.
7. Status open, raised today. Say what was checked and found. Ask one bounded question. Write it about the system, with no person, member or record in it.
8. Check that it parses: `knowledge.py get <repo>/<new id>`.
9. Commit:
   ```bash
   bash "${GREYBEARD_ROOT}/scripts/commit-data.sh" "ask: record <id>" output/knowledge-extraction/<repo>/open-questions.md
   ```
   Tell the user the ID. If the last line isn't a clean push, relay it.
