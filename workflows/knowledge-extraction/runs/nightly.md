# Nightly answer run

1. Greybeard root: the checkout this file is in. `GREYBEARD_DATA` as set, default `~/.greybeard-data`.
2. Repos: every directory under `$GREYBEARD_DATA/output/knowledge-extraction/` that has an `open-questions.md`.
3. Scorecard: add `--scorecard` when today is a Sunday in an even ISO week (`date +%u` is 7 and `date +%V` is even).
4. Run `answer questions for <repos…> --limit 5 [--scorecard]`, following `workflows/knowledge-extraction/ANSWER.md` exactly.

<!-- fence: frozen -->
5. Just before the final message, start the knowledge retro in its own thread, whatever this run's outcome (kill switch, nothing to answer and errors included). `<root>` is the Greybeard root:

   ```bash
   bb thread spawn --project "$(bb status --json | jq -r .project.id)" --parent-self --parent-notifications off \
     --title "[retro] Knowledge retro · $(date +%F)" --provider claude-code --reasoning-level high \
     --permission-mode auto --environment <root> \
     --prompt "[retro] /retro knowledge. Run the knowledge mode of the retro workflow (workflows/retro/KNOWLEDGE.md) from the greybeard checkout at <root> on main. Unattended: make the calls the mode allows, inside its fence, and never push greybeard."
   ```

   It waits for this thread to finish before it reads anything. A failed spawn goes in the report; don't retry it.
<!-- /fence -->

This run is unattended. Don't stop to ask. Never post to a tracker, chat or PR, and never connect to production except through the broker. Keep everything written PHI-free.

End with ANSWER.md's report and the retro thread's ID.
