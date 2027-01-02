# VEX: accepted findings

`app.openvex.json` is an [OpenVEX](https://openvex.dev) document. Trivy reads it with
`--vex`, in the CI gate and in the scheduled re-scan, so a finding that has been analysed
and shown not to affect this image stops failing builds, without hiding it from the
full SARIF report in the Security tab.

It is empty on purpose: the current image has no findings. Add a statement only with
evidence, for example when `govulncheck` (run in CI) shows the vulnerable function is
never called:

```json
{
  "vulnerability": { "name": "CVE-2026-00000" },
  "products": [
    {
      "@id": "pkg:oci/secure-supply-chain?repository_url=ghcr.io/hayzedak/secure-supply-chain",
      "subcomponents": [{ "@id": "pkg:golang/stdlib@v1.27.5" }]
    }
  ],
  "status": "not_affected",
  "justification": "vulnerable_code_not_in_execute_path",
  "impact_statement": "govulncheck reports the affected function as unreachable from the app."
}
```

Bump `version` and `timestamp` with every change, and review statements when the
affected package is upgraded.
