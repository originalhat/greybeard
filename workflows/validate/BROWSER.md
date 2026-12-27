# Driving a browser

Every greybeard workflow drives the browser through bb's `bb browser-automation`, never a Playwright MCP or a standalone Chromium. Two modes, each for one job:

| Mode | Use it for | Lifetime |
|------|-----------|----------|
| **Headless, with live preview** | All agent work: render checks, acceptance checks, exploration, design-audit captures | Renews to 30 min after each use, up to 8 hours |
| **BB desktop panel** | The hand-off, when the human looks at the change and gives feedback or approves | At most 30 minutes, not renewable |

## Headless (default)

```sh
HOST=$(bb status --json | jq -r '.thread.environment.hostId')
bb browser-automation open --backend local --headless --machine "$HOST" --json
```

- Keep the returned `id`. Print its `previewDirective` (`::browser-preview{session="<id>"}`) once, as a standalone line in your next message, so the human can watch.
- A subagent opens its own session and closes it before returning. Sessions belong to the thread, so the main thread can `bb browser-automation list` to find any left open.
- Drive it with short scripts. The page is a Puppeteer page plus DevBrowser's `snapshot()` and `shot()`.
- Write each script to a `.js` file with the Write tool, never a shell heredoc or a long inline `--script`: the removal safety check can't read inline JS and denies the command. Run it with the shared wrapper, which prints the decoded return value and any image paths:

```sh
bash ${GREYBEARD_ROOT}/workflows/validate/scripts/browser-run.sh <id> <file.js> [timeout]
```

- Keep inline `--script` for one-liners with no regex or quotes, e.g. `bb browser-automation run <id> --script 'return await (await browser.getPage("main")).snapshot()' --json`.

- Take a fresh `snapshot()` before using refs after any navigation or DOM change. Use only refs from that snapshot.
- `--timeout 2m` for slow pages (default 30s, max 120s). A timed-out run stops the session; open a new one.

### Common moves

| Need | Script |
|------|--------|
| Accessibility tree and refs | `return await p.snapshot()` |
| Type into a field | `await p.click("ref/e12"); await p.keyboard.type("qa-note")` |
| Viewport size | `await p.setViewport({width: 375, height: 667})` |
| Fail or slow a request | `await p.setRequestInterception(true); p.on("request", r => r.url().includes("/api/claims") ? r.respond({status: 503, body: "down"}) : r.continue())` (for a delay, `setTimeout(() => r.continue(), 5000)`) |
| Console errors | `p.on("console", m => m.type() === "error" && errors.push(m.text()))`, then return `errors` after the action |
| Back, forward, reload | `p.goBack()`, `p.goForward()`, `p.reload()` |
| Second tab | `const q = await browser.getPage("second")` |
| One element's screenshot | `const el = await p.$("#id"); await el.screenshot({path: "<absolute path>.png"})` |

This is Puppeteer, not Playwright. `p.setViewportSize` and `p.locator(...).screenshot` do not exist; use `p.setViewport` and `p.$(selector)`. When a call fails with "is not a function", look up the Puppeteer name before retrying.

`run --json` returns `{"text", "images", "exitCode", "hostId"}`. `text` is the script's return value as a JSON string, so decode it a second time (`jq -r .text | jq .`).

### Screenshots

- **To look at one:** `await p.shot({type: "jpeg", maxEdge: 960, quality: 70}); undefined` inside a run, or `bb browser-automation screenshot <id> --page main --json`. The JSON's `images[].path` is in the session's temp directory; read it with the image tool.
- **To keep one:** write it straight to its destination, `await p.screenshot({path: "<absolute path>.png", fullPage: true})`, or copy the returned path before closing. Closing deletes the session's temp directory.
- Name kept screenshots with the branch slug. They go in the run's `screens/` directory or thread storage, never in the repo checkout.

### Close

`bb browser-automation close <id> --json` when done. If it fails, run it again.

## Hand-off in the BB panel

When the run reaches the point where the human looks at the change and gives feedback or approves (implement's closing summary, a hand-run validate's report, a "show me" request), open the change in the BB browser panel so they can click through it themselves:

```sh
bb browser instances --host "$HOST" --json            # pick the instanceId; ask if there is more than one
bb browser-automation open --backend desktop --machine "$HOST" --desktop <instanceId> --json
```

- Navigate to the core page of the change and sign in with the local dev login if needed. The panel uses the BB browser's own profile, so a sign-in usually persists.
- Leave the session open for the human; don't close it. Say in the summary which page it's on.
- Only ever for local or non-production URLs, like everything else in validate.
- If no desktop instance is available, say so in one line and give the URL instead. Never fall back to opening a different browser.
