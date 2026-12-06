variable "service" {
  description = "Microservice name; also its Service Connect name (http://<service>:8080)."
  type        = string
}

variable "environment" {
  description = "Environment name."
  type        = string
}

variable "aws_region" {
  description = "AWS region, passed to the container as AWS_REGION."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (confused-deputy guard in the role trust policy)."
  type        = string
}

variable "cluster_arn" {
  description = "ECS cluster ARN."
  type        = string
}

variable "cluster_name" {
  description = "ECS cluster name."
  type        = string
}

variable "namespace_arn" {
  description = "Cloud Map namespace used by Service Connect."
  type        = string
}

variable "image" {
  description = "Full image reference including the release tag."
  type        = string
}

variable "ecr_repository_arn" {
  description = "Repository the execution role may pull from."
  type        = string
}

variable "cpu" {
  description = "Task CPU units."
  type        = number
}

variable "memory" {
  description = "Task memory (MiB)."
  type        = number
}

variable "desired_count" {
  description = "Tasks after deployment; also the autoscaling minimum."
  type        = number
}

variable "max_count" {
  description = "Autoscaling maximum."
  type        = number

  validation {
    condition     = var.max_count >= 1
    error_message = "max_count must be at least 1."
  }
}

variable "environment_variables" {
  description = "Plain container environment variables."
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Container environment variables read from Secrets Manager (name => valueFrom)."
  type        = map(string)
  default     = {}
}

variable "secret_arns" {
  description = "Secrets the execution role may read."
  type        = list(string)
  default     = []
}

variable "task_policy_json" {
  description = "Extra IAM permissions for the application (task role)."
  type        = string
  default     = null
}

variable "health_check_path" {
  description = "HTTP path the container health check calls."
  type        = string
}

variable "health_check_start_period" {
  description = "Seconds a starting container is given before health checks count."
  type        = number
}

variable "subnet_ids" {
  description = "Private subnets for the tasks."
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group of this service's tasks."
  type        = string
}

variable "target_group_arn" {
  description = "Load balancer target group (public services only)."
  type        = string
  default     = null
}

variable "kms_key_arn" {
  description = "Environment key (log group encryption, secret decryption)."
  type        = string
}

variable "log_retention_in_days" {
  description = "Container log retention."
  type        = number
}

variable "boundary_arn" {
  description = "Permissions boundary required on every role this layer creates."
  type        = string
}
