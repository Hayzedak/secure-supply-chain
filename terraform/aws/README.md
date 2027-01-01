# terraform/aws: GitHub OIDC to AWS, no access keys

Creates everything the pipeline needs to publish to Amazon ECR without storing any AWS
credentials in GitHub:

| Resource | Purpose |
|---|---|
| `aws_iam_openid_connect_provider` | Trusts GitHub's OIDC issuer (`token.actions.githubusercontent.com`) with audience `sts.amazonaws.com`. Set `create_oidc_provider = false` if the account already has one. |
| `aws_iam_role.publish` | Assumable only by workflow runs in `Hayzedak/secure-supply-chain` on `refs/heads/main` (exact `sub` match, `aud` pinned to STS). PRs, forks, other branches and other repos are refused by STS. |
| `aws_iam_role_policy.publish` | Push and read back on this one repository, plus `ecr:GetAuthorizationToken`. Nothing else. |
| `aws_ecr_repository.app` | Immutable tags, scan on push, encrypted with a customer-managed KMS key that rotates. |
| `aws_ecr_lifecycle_policy.app` | Keeps the newest 50 `sha-*` images. It never expires untagged manifests, because signatures and attestations are stored as untagged OCI referrers. |

## Use it

```bash
cd terraform/aws
terraform init
terraform apply                      # optionally -var region=... -var create_oidc_provider=false

# Turn on the ECR job in .github/workflows/ci.yml
gh variable set AWS_ROLE_ARN --body "$(terraform output -raw role_arn)"
gh variable set AWS_REGION   --body eu-west-1
```

The next push to `main` copies the verified image from GHCR to ECR by digest, signs it there
with the same keyless identity and verifies the signature. Nothing to rotate, nothing to leak.

## How the trust works

1. The job asks GitHub for an OIDC token (`permissions: id-token: write`). The token contains
   claims such as `sub: repo:Hayzedak/secure-supply-chain:ref:refs/heads/main` and `aud: sts.amazonaws.com`.
2. `aws-actions/configure-aws-credentials` calls `sts:AssumeRoleWithWebIdentity` with it.
3. STS checks the signature against the OIDC provider and evaluates the role's trust policy
   conditions. If they match, it returns credentials that expire within an hour.

## Checks in CI

`.github/workflows/terraform.yml` runs `terraform fmt`, `terraform validate`, tflint (with the
AWS ruleset) and a Trivy misconfiguration scan that fails on MEDIUM and above.
