output "role_arn" {
  description = "Set this as the AWS_ROLE_ARN repository variable to turn on the ECR publish job."
  value       = aws_iam_role.publish.arn
}

output "ecr_repository_url" {
  description = "Repository the pipeline pushes to."
  value       = aws_ecr_repository.app.repository_url
}

output "allowed_subjects" {
  description = "OIDC sub claims the role trusts."
  value       = local.allowed_subjects
}
