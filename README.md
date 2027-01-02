# secure-supply-chain

[![ci](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/ci.yml/badge.svg)](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/ci.yml)
[![admission](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/admission.yml/badge.svg)](https://github.com/Hayzedak/secure-supply-chain/actions/workflows/admission.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Hayzedak/secure-supply-chain/badge)](https://scorecard.dev/viewer/?uri=github.com/Hayzedak/secure-supply-chain)

A reference software supply chain for a container image, built on GitHub Actions and Sigstore.
Each image on `main` is tested, scanned, given an SBOM and SLSA build provenance, signed
keylessly and verified, and it can be traced back to the commit and workflow run that built
it. Tagged releases ship binaries with checksums, provenance and a signature. A Kyverno
admission policy, tested end to end on kind, makes sure a cluster only runs images that can
prove all of that. No signing keys or cloud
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
        actions/attest   (SLSA build provenance, in GitHub and next to the image in GHCR)
        cosign verify / verify-attestation / gh attestation verify,
          all pinned to this workflow's identity on main

 push tag v*  (release.yml)
   go test -> build linux/darwin x amd64/arm64 -> checksums.txt
   actions/attest   (SLSA provenance for every binary)
   cosign sign-blob (checksums.txt, keyless, Sigstore bundle)
   verify all of it -> GitHub release
```

Pull requests run everything up to and including the Trivy gate, but never push or sign.

## Admission control

[`policies/verify-images.yaml`](policies/verify-images.yaml) is a Kyverno
`ImageValidatingPolicy`. In any namespace labelled `supply-chain.hayzedak.dev/enforce=true`,
a Pod is admitted only if every image:

1. is signed keylessly by this repo's `ci.yml` workflow on `main` (checked against Rekor),
2. has a signed, non-empty SPDX SBOM attestation from the same identity, and
3. for this repo's own image, has SLSA build provenance from that workflow.

Kyverno then rewrites the tag to the verified digest, so the node pulls exactly what was checked.

The [admission workflow](.github/workflows/admission.yml) proves it on every policy change,
after every publish from `main`, and daily. It creates a kind cluster, installs Kyverno from a
checksum-verified manifest, applies the policy and runs [`tests/admission.sh`](tests/admission.sh):

| Case | Expected |
|---|---|
| `ghcr.io/hayzedak/secure-supply-chain:latest` | Admitted, tag rewritten to `@sha256:...` |
| `nginx` pinned by digest (not signed by us) | Rejected |
| `cgr.dev/chainguard/static` (validly signed, but by Chainguard's workflow) | Rejected: wrong identity |
| Unsigned image in a namespace without the label | Allowed (policy is opt-in per namespace) |

```bash
kubectl apply -f policies/verify-images.yaml
kubectl label namespace prod supply-chain.hayzedak.dev/enforce=true
kubectl -n prod run demo --image=ghcr.io/hayzedak/secure-supply-chain:latest
kubectl -n prod get pod demo -o jsonpath='{.spec.containers[0].image}'   # pinned digest
```

## Publish to AWS without keys

[`terraform/aws`](terraform/aws) sets up GitHub OIDC federation to AWS:
- an IAM role that only workflow runs on this repo's `main` branch can assume,
- a push-only policy scoped to one ECR repository,
- an immutable, KMS-encrypted, scan-on-push ECR repository.

Once `AWS_ROLE_ARN` is set as a repository variable, the `ecr` job copies the verified image
to ECR by digest and signs it there. No AWS access keys exist anywhere. See the
[Terraform README](terraform/aws/README.md).

## Staying secure after release

| What | How |
|---|---|
| Daily re-scan | [`rescan.yml`](.github/workflows/rescan.yml) scans the image that's published right now against fresh vulnerability data. New fixable HIGH/CRITICAL findings open (or update) one tracking issue labelled `vuln-rescan`, which closes itself once a re-scan is clean. |
| Reachability | `govulncheck` in CI only reports Go vulnerabilities in functions the app actually calls. |
| Accepted risk | [`.vex/app.openvex.json`](.vex/README.md) (OpenVEX) records findings that were analysed and don't affect the image. Trivy applies it in the gate and the re-scan, and the full report still shows everything. |
| Updates | [Renovate](.github/renovate.json5) proposes weekly PRs that keep actions pinned to SHAs and images to digests, after a 3-day waiting period. Security fixes skip the wait. The config is validated in CI. |
| Posture | [OpenSSF Scorecard](.github/workflows/scorecard.yml) grades the repo weekly and on every push to main (badge above). |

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

Check where it came from (SLSA provenance) with the GitHub CLI:

```bash
gh attestation verify oci://$IMAGE --repo Hayzedak/secure-supply-chain \
  --signer-workflow Hayzedak/secure-supply-chain/.github/workflows/ci.yml \
  --source-ref refs/heads/main
```

The identity check is what matters. A valid signature from some other workflow, fork or
person fails verification.

## Verify a release binary

```bash
TAG=v0.1.0
gh release download "$TAG" -R Hayzedak/secure-supply-chain -p 'ssc-app_*_linux_amd64' -p 'checksums.txt*'

# 1. The checksums file was signed by the release workflow for this tag
cosign verify-blob --bundle checksums.txt.sigstore.json \
  --certificate-identity "https://github.com/Hayzedak/secure-supply-chain/.github/workflows/release.yml@refs/tags/$TAG" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com checksums.txt

# 2. The binary matches the signed checksums
sha256sum --ignore-missing -c checksums.txt

# 3. The binary has provenance from this repo's release workflow
gh attestation verify "ssc-app_${TAG}_linux_amd64" --repo Hayzedak/secure-supply-chain \
  --signer-workflow Hayzedak/secure-supply-chain/.github/workflows/release.yml
```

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

All five phases are done. See [docs/roadmap.md](docs/roadmap.md).

## License

[MIT](LICENSE)
