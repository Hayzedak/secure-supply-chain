# Least privilege: push, read back (cosign needs to read the manifest it signs) and
# nothing else, on this one repository. GetAuthorizationToken has no resource-level
# permissions, so it has to be "*".
data "aws_iam_policy_document" "publish" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushAndSignThisRepository"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:DescribeImages",
      "ecr:ListImages",
    ]
    resources = [aws_ecr_repository.app.arn]
  }
}

resource "aws_iam_role_policy" "publish" {
  name   = "ecr-push-${var.ecr_repository_name}"
  role   = aws_iam_role.publish.id
  policy = data.aws_iam_policy_document.publish.json
}
