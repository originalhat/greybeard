# Lenses

Technical review criteria that are **generalized** and broadly applicable. Not specific to any repo, team, or business.

Each lens:
- Focuses on a single area of concern
- Is under 100 lines for quick skimmability
- Contains patterns, anti-patterns, and what to look for

## Available Lenses

| Category | Lenses |
|----------|--------|
| Security | AUTH-SECURITY, PHI-PII-HIPAA, EMBEDDED-INTEGRATION-SECURITY |
| React | REACT-HOOKS, REACT-PERFORMANCE, REACT-STATE, CLIENT-CACHE |
| TypeScript | TYPESCRIPT-TYPE-SAFETY, TYPESCRIPT-DEFENSIVE-CODE |
| Data | N-PLUS-ONE-QUERY, QUERY-EFFICIENCY, DATA-MIGRATION, IDEMPOTENCY, BULK-WRITE-SAFETY, CONCURRENCY-LOCKING, TRIGGER-COVERAGE, RECORD-LIFECYCLE |
| Integration | EXTERNAL-INTEGRATION-RESILIENCE |
| Rails | ROUTE-URL-HELPER-CONTEXT |
| Architecture | SEPARATION-OF-CONCERNS, EXTENSIBILITY, CLARITY-SIMPLICITY, OBJECT-DESIGN, OPPORTUNISTIC-REFACTOR, STRINGLY-TYPED-STATE |
| Infrastructure | CRON, JOB-CONFIGURATION, WEBSOCKET-BROADCAST |
| Compatibility | API-BREAKING-CHANGES, BROWSER-COMPATIBILITY, CLIENT-SERVER-DATA-CONTRACT, CROSS-ORIGIN-REQUEST, BEHAVIORAL-PARITY |
| Quality | TESTING-COVERAGE, TEST-AUDIT, DIFF-TRIM, ACCESSIBILITY |
| Risk | PR-RISK (every diff; a merge verdict, not findings) |
| Correctness | INVARIANTS, SILENT-FAILURE, RULE-OWNER |
| Domain | DOMAIN-KNOWLEDGE (requires extracted knowledge) |
| Design | DESIGN-CONSISTENCY (requires design audit) |

## Adding a New Lens

1. Create `{LENS-NAME}-REVIEWER.md`
2. Keep it under 100 lines
3. Focus on a single concern
4. Include: what to check, common issues, and examples
