# secure-supply-chain

[![ci](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/ci.yml/badge.svg)](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/ci.yml)

A reference software supply chain for a container image, built on GitHub Actions and Sigstore.
Each image on `main` is tested, scanned, given an SBOM, signed keylessly and verified, and
it can be traced back to the commit and workflow run that built it. No signing keys or cloud
credentials are stored anywhere.

The application is deliberately tiny (a Go HTTP service). The pipeline around it is the project.

## Pipeline

```text
 push to main
   |
   +-- test ........ gofmt, go vet, go test -race, hadolint
   |
   +-- image
        build (buildx, cached) -> load locally
        Trivy  -> SARIF to GitHub code scanning (all findings)
               -> gate: fail on fixable HIGH/CRITICAL
        push to ghcr.io/hayzedak/secure-supply-chain (by digest)
        Syft   -> SPDX JSON SBOM (also a workflow artifact)
        cosign sign      (keyless: GitHub OIDC -> Fulcio cert -> Rekor log)
        cosign attest    (SBOM as a signed in-toto attestation)
        cosign verify / verify-attestation against this workflow's identity
```

Pull requests run everything up to and including the Trivy gate, but never push or sign.

## Verify an image yourself

You need [cosign](https://docs.sigstore.dev/cosign/system_config/installation/) 2.x or later.

```bash
IMAGE=ghcr.io/hayzedak/secure-supply-chain:latest
IDENTITY=https://github.com/Hayzedak/secure-supply-chain/.github/workflows/ci.yml@refs/heads/main
ISSUER=https://token.actions.githubusercontent.com

# Was it signed by this repo's CI on main (and not by anyone else)?
cosign verify --certificate-identity "$IDENTITY" --certificate-oidc-issuer "$ISSUER" "$IMAGE"

# Read its SBOM, which is signed by the same identity
cosign verify-attestation --type spdxjson \
  --certificate-identity "$IDENTITY" --certificate-oidc-issuer "$ISSUER" "$IMAGE" \
  | jq -r '.payload' | base64 -d | jq '.predicate.packages[].name'
```

The identity check is what matters. A valid signature from some other workflow, fork or
person fails verification.

## Hardening choices

| Choice | Why |
|---|---|
| Actions pinned to commit SHAs | A tag can be moved to malicious code; a SHA can't. |
| Trivy installed from a checksum-verified tarball, not `trivy-action` | The action's tags were hijacked in March 2026 ([CVE-2026-33634](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)). Pinning a checksum keeps a tampered download out. |
| Base images pinned by digest | The same Dockerfile always builds on the same bytes. |
| Distroless `static` runtime, numeric uid 65532 | No shell or package manager to exploit. A numeric uid lets Kubernetes `runAsNonRoot` verify it. |
| `-trimpath -buildvcs=false`, static binary | Smaller, reproducible builds that don't leak build paths. |
| `permissions: contents: read` by default | Only the image job gets `packages`, `id-token` and `security-events` write. |
| `persist-credentials: false` on checkout | Later steps can't reuse the job token to push to the repo. |
| Sign and verify by digest | Tags are mutable; the digest is the image. |

## Run it locally

```bash
docker build -t ssc-app .
docker run --rm -p 8080:8080 ssc-app
curl localhost:8080/healthz      # ok
curl localhost:8080/version      # {"commit":"unknown","version":"dev"}

cd app && go test -race ./...
```

## Roadmap

Next: SLSA provenance, Kyverno admission control that only admits images signed by this
workflow, GitHub OIDC to AWS with no access keys, and continuous re-scanning.
See [docs/roadmap.md](docs/roadmap.md).

## License

[MIT](LICENSE)
