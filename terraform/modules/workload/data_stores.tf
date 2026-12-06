# Each service owns its store; none is reachable from outside its security group.
# Master passwords are generated and kept by RDS in Secrets Manager (never in state).

locals {
  databases = {
    catalog = { engine = "mysql", engine_version = "8.4", port = 3306, sg = "catalog-db" }
    orders  = { engine = "postgres", engine_version = "17", port = 5432, sg = "orders-db" }
  }
}

resource "aws_db_instance" "this" {
  for_each = local.databases

  identifier     = "${local.name}-${each.key}"
  engine         = each.value.engine
  engine_version = each.value.engine_version
  instance_class = var.database.instance_class
  port           = each.value.port

  db_name                       = each.key
  username                      = each.key
  manage_master_user_password   = true
  master_user_secret_kms_key_id = local.kms_key_arn

  allocated_storage     = var.database.allocated_storage
  max_allocated_storage = var.database.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = local.kms_key_arn

  db_subnet_group_name   = local.platform.db_subnet_group_name
  vpc_security_group_ids = [aws_security_group.data[each.value.sg].id]
  publicly_accessible    = false
  multi_az               = var.database.multi_az

  iam_database_authentication_enabled = true
  auto_minor_version_upgrade          = true
  apply_immediately                   = true
  backup_retention_period             = var.database.backup_retention_period
  copy_tags_to_snapshot               = true
  deletion_protection                 = var.protect_data
  skip_final_snapshot                 = !var.protect_data
  final_snapshot_identifier           = var.protect_data ? "${local.name}-${each.key}-final" : null
}

resource "aws_elasticache_replication_group" "checkout" {
  replication_group_id = "${local.name}-checkout"
  description          = "checkout session store"
  engine               = "valkey"
  engine_version       = "8.0"
  node_type            = var.cache.node_type
  num_cache_clusters   = var.cache.num_cache_clusters
  port                 = 6379

  automatic_failover_enabled = var.cache.num_cache_clusters > 1
  multi_az_enabled           = var.cache.num_cache_clusters > 1

  subnet_group_name  = local.platform.cache_subnet_group_name
  security_group_ids = [aws_security_group.data["checkout-cache"].id]

  at_rest_encryption_enabled = true
  kms_key_id                 = local.kms_key_arn
  transit_encryption_enabled = true

  auto_minor_version_upgrade = true
  apply_immediately          = true
  snapshot_retention_limit   = var.protect_data ? 1 : 0
}

resource "aws_dynamodb_table" "carts" {
  name         = "${local.name}-carts"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  # Name and key are fixed by the cart service's entity mapping.
  global_secondary_index {
    name            = "idx_global_customerId"
    projection_type = "ALL"

    key_schema {
      attribute_name = "customerId"
      key_type       = "HASH"
    }
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = local.kms_key_arn
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.protect_data
}

resource "aws_sqs_queue" "orders_events_dlq" {
  name                      = "${local.name}-orders-events-dlq"
  kms_master_key_id         = local.kms_key_arn
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "orders_events" {
  name              = "${local.name}-orders-events"
  kms_master_key_id = local.kms_key_arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.orders_events_dlq.arn
    maxReceiveCount     = 5
  })
}
