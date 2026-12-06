variable "aws_region" {
  description = "AWS region."
  type        = string
}

variable "environment" {
  description = "Environment name."
  type        = string
}

variable "service_versions" {
  description = "Released image version per microservice."
  type        = map(string)
}

variable "service_sizing" {
  description = "Fargate size and task counts per microservice."
  type = map(object({
    cpu           = number
    memory        = number
    desired_count = number
    max_count     = number
  }))
}

variable "database" {
  description = "RDS settings."
  type = object({
    instance_class          = string
    allocated_storage       = number
    max_allocated_storage   = number
    multi_az                = bool
    backup_retention_period = number
  })
}

variable "cache" {
  description = "ElastiCache settings."
  type = object({
    node_type          = string
    num_cache_clusters = number
  })
}

variable "protect_data" {
  description = "Deletion protection and final snapshots for data stores."
  type        = bool
}

variable "enable_waf" {
  description = "Attach AWS WAF to the load balancer."
  type        = bool
}

variable "container_insights" {
  description = "ECS Container Insights mode."
  type        = string
}

variable "log_retention_in_days" {
  description = "Container log retention."
  type        = number
}

variable "alb_log_retention_in_days" {
  description = "Load balancer access log retention."
  type        = number
}

# Set by the pipeline from the ALERT_EMAIL secret (TF_VAR_alert_email); never committed.
variable "alert_email" {
  description = "Alarm notification address."
  type        = string
  default     = null
  sensitive   = true
}
