# Security Testing

Scans an entire repository for security vulnerabilities and produces one prioritized report, ranked Critical, High, Medium, Low.

```
pen test <repo-name>
catch up security for <repo-name>
```

## How it works

1. **Segment** the repo into units that can be scanned in parallel
2. **Scan** each segment against the applicable lenses
3. **Consolidate**: deduplicate, fact-check, and rank every finding
4. Write the prioritized report

`catch up` scans only what changed since the last scanned commit.

## Lenses

API Security, Auth Bypass, Authorization Escalation, Cryptography, Dependency Vulnerabilities, File Upload, HIPAA Compliance, Infrastructure Config, Injection, Insecure Deserialization, Logging and Monitoring, Mass Assignment, Mobile Security, PHI Exposure, Session Management, SSRF, XSS.

## Output

In `$GREYBEARD_DATA/output/security-testing/{repo}/`:

- `security-report.md`: the prioritized report, kept up to date across runs
- `segment-manifest.md`: how the repo was partitioned
- `scans/`: raw per-segment findings

Full agent instructions: [`AGENTS.md`](AGENTS.md).
