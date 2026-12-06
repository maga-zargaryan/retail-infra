variable "environment" {
  description = "Environment name (dev or prod); selects the platform contract under /retail-store/<environment>/."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "service_versions" {
  description = "Released image version of each microservice (ECR tag, e.g. 1.2.0). Bumping one redeploys only that service."
  type        = map(string)

  validation {
    condition     = toset(keys(var.service_versions)) == toset(["ui", "catalog", "cart", "checkout", "orders"])
    error_message = "service_versions must list exactly ui, catalog, cart, checkout and orders."
  }

  validation {
    condition     = alltrue([for v in values(var.service_versions) : can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", v))])
    error_message = "Versions must be X.Y.Z, matching the release tags <service>/vX.Y.Z."
  }
}

variable "service_sizing" {
  description = "Fargate size and task counts per microservice."
  type = map(object({
    cpu           = number
    memory        = number
    desired_count = number
    max_count     = number
  }))

  validation {
    condition     = toset(keys(var.service_sizing)) == toset(["ui", "catalog", "cart", "checkout", "orders"])
    error_message = "service_sizing must list exactly ui, catalog, cart, checkout and orders."
  }

  validation {
    condition     = alltrue([for s in values(var.service_sizing) : s.desired_count >= 1 && s.max_count >= s.desired_count])
    error_message = "Each service needs desired_count >= 1 and max_count >= desired_count."
  }
}

variable "database" {
  description = "RDS settings shared by the catalog (MySQL) and orders (PostgreSQL) databases."
  type = object({
    instance_class          = string
    allocated_storage       = number
    max_allocated_storage   = number
    multi_az                = bool
    backup_retention_period = number
  })
}

variable "cache" {
  description = "ElastiCache (Valkey) settings for checkout."
  type = object({
    node_type          = string
    num_cache_clusters = number
  })

  validation {
    condition     = var.cache.num_cache_clusters >= 1
    error_message = "num_cache_clusters must be at least 1."
  }
}

variable "protect_data" {
  description = "Deletion protection and final snapshots for data stores. Keep false where environments are destroyed after each test."
  type        = bool
}

variable "enable_waf" {
  description = "Attach an AWS WAF web ACL (managed rules + rate limit) to the load balancer."
  type        = bool
}

variable "container_insights" {
  description = "ECS Container Insights mode: enhanced, enabled or disabled."
  type        = string

  validation {
    condition     = contains(["enhanced", "enabled", "disabled"], var.container_insights)
    error_message = "container_insights must be enhanced, enabled or disabled."
  }
}

variable "log_retention_in_days" {
  description = "Container log retention."
  type        = number
}

variable "alb_log_retention_in_days" {
  description = "Load balancer access log retention."
  type        = number
}

variable "alert_email" {
  description = "Address subscribed to the alarm topic; null or empty skips the subscription."
  type        = string
  default     = null
  sensitive   = true
}
