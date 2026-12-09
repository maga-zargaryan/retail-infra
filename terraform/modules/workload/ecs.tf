resource "aws_service_discovery_http_namespace" "this" {
  name        = local.name
  description = "Service Connect namespace for ${local.name}"
}

resource "aws_ecs_cluster" "this" {
  name = local.name

  setting {
    name  = "containerInsights"
    value = var.container_insights
  }

  service_connect_defaults {
    namespace = aws_service_discovery_http_namespace.this.arn
  }
}

locals {
  db_secret = { for k, db in aws_db_instance.this : k => db.master_user_secret[0].secret_arn }

  # Settings documented in each service's README (RETAIL_<SERVICE>_*).
  service_environment = {
    ui = {
      RETAIL_UI_ENDPOINTS_CATALOG  = "http://catalog:8080"
      RETAIL_UI_ENDPOINTS_CARTS    = "http://cart:8080"
      RETAIL_UI_ENDPOINTS_CHECKOUT = "http://checkout:8080"
      RETAIL_UI_ENDPOINTS_ORDERS   = "http://orders:8080"
    }
    catalog = {
      RETAIL_CATALOG_PERSISTENCE_PROVIDER = "mysql"
      RETAIL_CATALOG_PERSISTENCE_ENDPOINT = aws_db_instance.this["catalog"].endpoint
      RETAIL_CATALOG_PERSISTENCE_DB_NAME  = aws_db_instance.this["catalog"].db_name
    }
    cart = {
      RETAIL_CART_PERSISTENCE_PROVIDER              = "dynamodb"
      RETAIL_CART_PERSISTENCE_DYNAMODB_TABLE_NAME   = aws_dynamodb_table.carts.name
      RETAIL_CART_PERSISTENCE_DYNAMODB_CREATE_TABLE = "false"
    }
    checkout = {
      RETAIL_CHECKOUT_PERSISTENCE_PROVIDER  = "redis"
      RETAIL_CHECKOUT_PERSISTENCE_REDIS_URL = "rediss://${aws_elasticache_replication_group.checkout.primary_endpoint_address}:6379"
      RETAIL_CHECKOUT_ENDPOINTS_ORDERS      = "http://orders:8080"
    }
    orders = {
      RETAIL_ORDERS_PERSISTENCE_PROVIDER = "postgres"
      RETAIL_ORDERS_PERSISTENCE_ENDPOINT = aws_db_instance.this["orders"].endpoint
      RETAIL_ORDERS_PERSISTENCE_NAME     = aws_db_instance.this["orders"].db_name
      RETAIL_ORDERS_MESSAGING_PROVIDER   = "sqs"
      RETAIL_ORDERS_MESSAGING_SQS_TOPIC  = aws_sqs_queue.orders_events.name
    }
  }

  # Database credentials are injected by ECS from the RDS-managed secret's JSON keys.
  service_secrets = {
    ui       = {}
    cart     = {}
    checkout = {}
    catalog = {
      RETAIL_CATALOG_PERSISTENCE_USER     = "${local.db_secret.catalog}:username::"
      RETAIL_CATALOG_PERSISTENCE_PASSWORD = "${local.db_secret.catalog}:password::"
    }
    orders = {
      RETAIL_ORDERS_PERSISTENCE_USERNAME = "${local.db_secret.orders}:username::"
      RETAIL_ORDERS_PERSISTENCE_PASSWORD = "${local.db_secret.orders}:password::"
    }
  }

  service_secret_arns = {
    ui       = []
    cart     = []
    checkout = []
    catalog  = [local.db_secret.catalog]
    orders   = [local.db_secret.orders]
  }

  service_task_policy = {
    ui       = null
    catalog  = null
    checkout = null
    cart     = data.aws_iam_policy_document.cart.json
    orders   = data.aws_iam_policy_document.orders.json
  }
}

# cart: its own table and index only.
data "aws_iam_policy_document" "cart" {
  statement {
    sid = "CartTable"
    actions = [
      "dynamodb:BatchGetItem",
      "dynamodb:BatchWriteItem",
      "dynamodb:DeleteItem",
      "dynamodb:DescribeTable",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:Query",
      "dynamodb:Scan",
      "dynamodb:UpdateItem",
    ]
    resources = [aws_dynamodb_table.carts.arn, "${aws_dynamodb_table.carts.arn}/index/*"]
  }

  statement {
    sid       = "CartTableKey"
    actions   = ["kms:Decrypt", "kms:DescribeKey", "kms:Encrypt", "kms:GenerateDataKey*", "kms:ReEncrypt*"]
    resources = [local.kms_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["dynamodb.${local.region}.amazonaws.com"]
    }
  }
}

# orders: publish to its own events queue only.
data "aws_iam_policy_document" "orders" {
  statement {
    sid       = "PublishOrderEvents"
    actions   = ["sqs:GetQueueAttributes", "sqs:GetQueueUrl", "sqs:SendMessage"]
    resources = [aws_sqs_queue.orders_events.arn]
  }

  statement {
    sid       = "OrderEventsKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [local.kms_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["sqs.${local.region}.amazonaws.com"]
    }
  }
}

# Service Connect gives a task the names of the services that exist when it starts,
# so services are created in call order: callees first, then their callers.
#   1. catalog, cart, orders (call nobody)   2. checkout (calls orders)   3. ui (calls all)
locals {
  service_inputs = {
    for svc, cfg in local.services : svc => {
      image                 = "${data.aws_ssm_parameter.ecr[svc].insecure_value}:${var.service_versions[svc]}"
      ecr_repository_arn    = "arn:${local.partition}:ecr:${local.region}:${local.account_id}:repository/retail-store/${svc}"
      sizing                = var.service_sizing[svc]
      environment_variables = local.service_environment[svc]
      secrets               = local.service_secrets[svc]
      secret_arns           = local.service_secret_arns[svc]
      task_policy_json      = local.service_task_policy[svc]
      health_check_path     = cfg.health_check_path
      start_period          = cfg.start_period
      security_group_id     = aws_security_group.service[svc].id
      target_group_arn      = svc == "ui" ? aws_lb_target_group.ui.arn : null
    }
  }

  service_tiers = {
    backend  = ["catalog", "cart", "orders"]
    checkout = ["checkout"]
    frontend = ["ui"]
  }

  # All services, whichever tier created them (alarms, outputs).
  service_modules = merge(module.backend, module.checkout, module.frontend)
}

module "backend" {
  source   = "../ecs-service"
  for_each = { for svc in local.service_tiers.backend : svc => local.service_inputs[svc] }

  service      = each.key
  environment  = var.environment
  aws_region   = local.region
  account_id   = local.account_id
  boundary_arn = local.boundary_arn

  cluster_arn   = aws_ecs_cluster.this.arn
  cluster_name  = aws_ecs_cluster.this.name
  namespace_arn = aws_service_discovery_http_namespace.this.arn

  image              = each.value.image
  ecr_repository_arn = each.value.ecr_repository_arn
  cpu                = each.value.sizing.cpu
  memory             = each.value.sizing.memory
  desired_count      = each.value.sizing.desired_count
  max_count          = each.value.sizing.max_count

  environment_variables     = each.value.environment_variables
  secrets                   = each.value.secrets
  secret_arns               = each.value.secret_arns
  task_policy_json          = each.value.task_policy_json
  health_check_path         = each.value.health_check_path
  health_check_start_period = each.value.start_period

  subnet_ids            = local.app_subnet_ids
  security_group_id     = each.value.security_group_id
  target_group_arn      = each.value.target_group_arn
  kms_key_arn           = local.kms_key_arn
  log_retention_in_days = var.log_retention_in_days
}

module "checkout" {
  source   = "../ecs-service"
  for_each = { for svc in local.service_tiers.checkout : svc => local.service_inputs[svc] }

  service      = each.key
  environment  = var.environment
  aws_region   = local.region
  account_id   = local.account_id
  boundary_arn = local.boundary_arn

  cluster_arn   = aws_ecs_cluster.this.arn
  cluster_name  = aws_ecs_cluster.this.name
  namespace_arn = aws_service_discovery_http_namespace.this.arn

  image              = each.value.image
  ecr_repository_arn = each.value.ecr_repository_arn
  cpu                = each.value.sizing.cpu
  memory             = each.value.sizing.memory
  desired_count      = each.value.sizing.desired_count
  max_count          = each.value.sizing.max_count

  environment_variables     = each.value.environment_variables
  secrets                   = each.value.secrets
  secret_arns               = each.value.secret_arns
  task_policy_json          = each.value.task_policy_json
  health_check_path         = each.value.health_check_path
  health_check_start_period = each.value.start_period

  subnet_ids            = local.app_subnet_ids
  security_group_id     = each.value.security_group_id
  target_group_arn      = each.value.target_group_arn
  kms_key_arn           = local.kms_key_arn
  log_retention_in_days = var.log_retention_in_days

  depends_on = [module.backend]
}

module "frontend" {
  source   = "../ecs-service"
  for_each = { for svc in local.service_tiers.frontend : svc => local.service_inputs[svc] }

  service      = each.key
  environment  = var.environment
  aws_region   = local.region
  account_id   = local.account_id
  boundary_arn = local.boundary_arn

  cluster_arn   = aws_ecs_cluster.this.arn
  cluster_name  = aws_ecs_cluster.this.name
  namespace_arn = aws_service_discovery_http_namespace.this.arn

  image              = each.value.image
  ecr_repository_arn = each.value.ecr_repository_arn
  cpu                = each.value.sizing.cpu
  memory             = each.value.sizing.memory
  desired_count      = each.value.sizing.desired_count
  max_count          = each.value.sizing.max_count

  environment_variables     = each.value.environment_variables
  secrets                   = each.value.secrets
  secret_arns               = each.value.secret_arns
  task_policy_json          = each.value.task_policy_json
  health_check_path         = each.value.health_check_path
  health_check_start_period = each.value.start_period

  subnet_ids            = local.app_subnet_ids
  security_group_id     = each.value.security_group_id
  target_group_arn      = each.value.target_group_arn
  kms_key_arn           = local.kms_key_arn
  log_retention_in_days = var.log_retention_in_days

  # Callees must be registered first; the target group needs its listener.
  depends_on = [module.backend, module.checkout, aws_lb_listener.https]
}

moved {
  from = module.service["catalog"]
  to   = module.backend["catalog"]
}

moved {
  from = module.service["cart"]
  to   = module.backend["cart"]
}

moved {
  from = module.service["orders"]
  to   = module.backend["orders"]
}

moved {
  from = module.service["checkout"]
  to   = module.checkout["checkout"]
}

moved {
  from = module.service["ui"]
  to   = module.frontend["ui"]
}
