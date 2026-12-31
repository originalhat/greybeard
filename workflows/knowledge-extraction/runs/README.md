# Scheduled runs

The prompt each scheduled knowledge run reads. An automation's own prompt only says "follow `runs/<file>`", so a change to a run happens here, in git, where it can be reviewed and reverted. The knowledge retro may tune these files within its fence.

| File | Runs |
|------|------|
| `nightly.md` | The answer run, every evening but the catch-up's; it ends by starting the knowledge retro in its own thread |
| `catch-up.md` | The weekly code catch-up for every extracted repo |
