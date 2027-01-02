# Roadmap

The goal: every image that reaches a cluster can be traced back to the exact commit and
workflow that built it, with a known bill of materials, and anything that can't prove that
is rejected at admission. No long-lived keys or cloud credentials anywhere.

| Phase | Scope | Status |
|---|---|---|
| 1. Build, scan, sign | Go sample app; distroless, non-root, digest-pinned image; CI with tests, hadolint, Trivy (SARIF to code scanning plus a fixable HIGH/CRITICAL gate), Syft SPDX SBOM, keyless cosign signing and SBOM attestation, verification in the same run | Done |
| 2. Provenance | SLSA build provenance for the image (GitHub artifact attestations, also pushed to GHCR) verified with `gh attestation verify`; release workflow on v* tags with static binaries, checksums, per-binary provenance and a keyless signature on the checksums, all verified before publishing | Done |
| 3. Admission control | Kyverno `ImageValidatingPolicy` (CEL) that requires a signature from this repo's workflow identity, a signed SPDX SBOM and SLSA provenance, and pins tags to digests; kind cluster in CI proving the signed image is admitted while an unsigned image and an image signed by another identity are rejected | Done |
| 4. Cloud without keys | Terraform for GitHub OIDC to AWS: OIDC provider, a role whose trust policy exactly matches this repo on main, a push-only policy on one ECR repository (immutable, KMS, scan on push); an ECR job that copies the verified image by digest and signs it there, off until `AWS_ROLE_ARN` is set; fmt, validate, tflint and Trivy config checks in CI | Done |
| 5. Continuous assurance | Daily re-scan of the published digest that opens, updates and closes one tracking issue; govulncheck reachability in CI; OpenVEX file applied by Trivy; OpenSSF Scorecard; Renovate pinning actions to SHAs and images to digests with a 3-day waiting period; runtime base moved to distroless Debian 13 (zero findings) | Done |

Ground rules for every phase:

- Third-party actions pinned to a full commit SHA; tools downloaded with a pinned checksum.
- Base images pinned by digest.
- Workflows default to `contents: read`; each job asks only for the permissions it uses.
- Sign and verify by digest, never by tag.
