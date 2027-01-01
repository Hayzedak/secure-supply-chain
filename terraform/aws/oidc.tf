# GitHub Actions gets short-lived AWS credentials by exchanging its OIDC token
# with STS (AssumeRoleWithWebIdentity). No access keys are stored anywhere.

locals {
  github_oidc_url   = "https://token.actions.githubusercontent.com"
  github_oidc_host  = "token.actions.githubusercontent.com"
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn

  # sub claim format for a push: repo:<owner>/<name>:ref:<ref>
  allowed_subjects = [for ref in var.allowed_refs : "repo:${var.github_repository}:ref:${ref}"]
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]
  # No thumbprint_list: IAM validates GitHub's certificate against its own trusted CAs.
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1
  url   = local.github_oidc_url
}

data "aws_iam_policy_document" "trust" {
  statement {
    sid     = "GitHubActionsOIDC"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    # The audience must be STS, so a token minted for another service can't be replayed here.
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Exact match on repo and ref. StringLike with wildcards such as repo:org/* is the
    # classic misconfiguration that lets any repo (or fork PR) in the org assume the role.
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:sub"
      values   = local.allowed_subjects
    }
  }
}

resource "aws_iam_role" "publish" {
  name                 = "github-${replace(var.github_repository, "/", "-")}-publish"
  description          = "Assumed by GitHub Actions in ${var.github_repository} to push and sign images in ECR."
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
}
