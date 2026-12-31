# Ask

Answers a question about how your apps work from the domain knowledge greybeard has recorded: business rules, open questions, glossary terms and on-call runbooks. Every claim carries an ID and a `path:line` you can open, so you can check it instead of trusting it.

```
ask how does a refund reach the ledger in myapp
what do we know about trial expiry?
ask who can cancel an order in myapp --record
```

## What you get

- The short answer first
- A citation for each claim, with the rule's confidence
- Open questions that bear on the answer
- A warning when the cited files changed since the knowledge was extracted
- When the records don't settle it, an answer from the code at `origin/main`, labelled as such

It changes nothing. With `--record`, a question that neither the records nor the code can answer is added to the repo's open questions, so a later `answer questions for <repo>` run picks it up.

It needs a knowledge base first: `extract knowledge from <repo>`.

Full agent instructions: [`AGENTS.md`](AGENTS.md).
