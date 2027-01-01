variable "region" {
  description = "AWS region for the ECR repository."
  type        = string
  default     = "eu-west-1"
}

variable "github_repository" {
  description = "GitHub repository (owner/name) allowed to assume the publish role."
  type        = string
  default     = "Hayzedak/secure-supply-chain"

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "Use the owner/name form, for example Hayzedak/secure-supply-chain."
  }
}

variable "allowed_refs" {
  description = "Git refs whose workflow runs may assume the role. Only main by default, so PRs and forks can't publish."
  type        = list(string)
  default     = ["refs/heads/main"]

  validation {
    condition     = length(var.allowed_refs) > 0 && alltrue([for r in var.allowed_refs : startswith(r, "refs/")])
    error_message = "List at least one full ref such as refs/heads/main or refs/tags/v1.0.0."
  }
}

variable "create_oidc_provider" {
  description = "Create the GitHub OIDC provider. Set false if the account already has one (there can only be one per URL)."
  type        = bool
  default     = true
}

variable "ecr_repository_name" {
  description = "Name of the ECR repository the pipeline publishes to."
  type        = string
  default     = "secure-supply-chain"
}

variable "image_retention_count" {
  description = "How many sha-* tagged images to keep."
  type        = number
  default     = 50
}
