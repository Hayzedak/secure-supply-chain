# Roadmap

The goal: every image that reaches a cluster can be traced back to the exact commit and
workflow that built it, with a known bill of materials, and anything that can't prove that
is rejected at admission. No long-lived keys or cloud credentials anywhere.

| Phase | Scope | Status |
|---|---|---|
| 1. Build, scan, sign | Go sample app; distroless, non-root, digest-pinned image; CI with tests, hadolint, Trivy (SARIF to code scanning plus a fixable HIGH/CRITICAL gate), Syft SPDX SBOM, keyless cosign signing and SBOM attestation, verification in the same run | Done |
| 2. Provenance | SLSA build provenance for the image (GitHub artifact attestations, also pushed to GHCR) verified with `gh attestation verify`; release workflow on v* tags with static binaries, checksums, per-binary provenance and a keyless signature on the checksums, all verified before publishing | Done |
| 3. Admission control | Kyverno `ImageValidatingPolicy` (CEL) that requires a signature from this repo's workflow identity, a signed SPDX SBOM and SLSA provenance, and pins tags to digests; kind cluster in CI proving the signed image is admitted while an unsigned image and an image signed by another identity are rejected | Done |
| 4. Cloud without keys | GitHub OIDC to AWS (IAM OIDC provider plus a role whose trust policy is limited to this repo and branch) in Terraform; push to ECR and sign there; no access keys in secrets | Planned |
| 5. Continuous assurance | Scheduled re-scan of published digests against fresh vulnerability data, VEX statements for accepted findings, OpenSSF Scorecard, Renovate with digest pinning for images and actions | Planned |

Ground rules for every phase:

- Third-party actions pinned to a full commit SHA; tools downloaded with a pinned checksum.
- Base images pinned by digest.
- Workflows default to `contents: read`; each job asks only for the permissions it uses.
- Sign and verify by digest, never by tag.
