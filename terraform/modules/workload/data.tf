data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_partition" "current" {}

# Platform contract (retail-platform-infra) and bootstrap values; never remote state.
data "aws_ssm_parameter" "platform" {
  for_each = toset([
    "vpc_id",
    "vpc_cidr",
    "public_subnet_ids",
    "app_subnet_ids",
    "db_subnet_group_name",
    "cache_subnet_group_name",
    "endpoint_sg_id",
    "s3_prefix_list_id",
    "dynamodb_prefix_list_id",
    "kms_key_arn",
    "acm_certificate_arn",
    "domain_name",
    "route53_zone_id",
  ])

  name = "/retail-store/${var.environment}/${each.value}"
}

data "aws_ssm_parameter" "ecr" {
  for_each = local.services

  name = "/retail-store/shared/ecr/${each.key}"
}

data "aws_ssm_parameter" "boundary_arn" {
  name = "/retail-store/boundary_arn"
}

locals {
  name       = "retail-${var.environment}"
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
  partition  = data.aws_partition.current.partition

  platform          = { for k, p in data.aws_ssm_parameter.platform : k => p.insecure_value }
  public_subnet_ids = split(",", local.platform.public_subnet_ids)
  app_subnet_ids    = split(",", local.platform.app_subnet_ids)
  kms_key_arn       = local.platform.kms_key_arn
  boundary_arn      = data.aws_ssm_parameter.boundary_arn.insecure_value

  # Who calls whom (Service Connect, port 8080). Drives the security group rules.
  services = {
    ui       = { health_check_path = "/actuator/health", start_period = 120, callees = ["catalog", "cart", "checkout", "orders"] }
    catalog  = { health_check_path = "/health", start_period = 30, callees = [] }
    cart     = { health_check_path = "/actuator/health", start_period = 120, callees = [] }
    checkout = { health_check_path = "/health", start_period = 30, callees = ["orders"] }
    orders   = { health_check_path = "/actuator/health", start_period = 120, callees = [] }
  }
}
