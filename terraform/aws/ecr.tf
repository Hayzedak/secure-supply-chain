resource "aws_kms_key" "ecr" {
  description             = "Encrypts images in the ${var.ecr_repository_name} ECR repository."
  enable_key_rotation     = true
  deletion_window_in_days = 30
}

resource "aws_kms_alias" "ecr" {
  name          = "alias/ecr-${var.ecr_repository_name}"
  target_key_id = aws_kms_key.ecr.key_id
}

resource "aws_ecr_repository" "app" {
  name = var.ecr_repository_name

  # A pushed tag can never be moved to different content. The pipeline only pushes
  # sha-<commit> tags, so it never needs to overwrite one.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.ecr.arn
  }
}

# Keep the newest sha-* images. There is deliberately no rule that expires untagged
# images: cosign signatures and attestations are untagged OCI referrers, and expiring
# them would make every image fail verification at admission.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the newest ${var.image_retention_count} sha-* images"
      selection = {
        tagStatus     = "tagged"
        tagPrefixList = ["sha-"]
        countType     = "imageCountMoreThan"
        countNumber   = var.image_retention_count
      }
      action = { type = "expire" }
    }]
  })
}
