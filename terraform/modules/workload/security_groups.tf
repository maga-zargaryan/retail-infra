# One security group per tier; every allowed path is an explicit rule. Tasks have
# no internet egress: AWS APIs are reached through the platform's VPC endpoints.

resource "aws_security_group" "alb" {
  name        = "${local.name}-alb"
  description = "Public load balancer"
  vpc_id      = local.platform.vpc_id
}

resource "aws_security_group" "service" {
  for_each = local.services

  name        = "${local.name}-${each.key}"
  description = "${each.key} tasks"
  vpc_id      = local.platform.vpc_id
}

resource "aws_security_group" "data" {
  for_each = { catalog-db = "catalog MySQL", orders-db = "orders PostgreSQL", checkout-cache = "checkout Valkey" }

  name        = "${local.name}-${each.key}"
  description = each.value
  vpc_id      = local.platform.vpc_id
}

# --- Internet -> ALB -> ui ---------------------------------------------------

#trivy:ignore:AVD-AWS-0107 Public storefront: the load balancer must accept HTTPS from anywhere.
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

#trivy:ignore:AVD-AWS-0107 Only redirects to HTTPS.
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (redirected to HTTPS)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ui" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To ui tasks"
  referenced_security_group_id = aws_security_group.service["ui"].id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_ingress_rule" "ui_from_alb" {
  security_group_id            = aws_security_group.service["ui"].id
  description                  = "From the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

# --- Service to service (Service Connect) -------------------------------------

locals {
  service_edges = merge([
    for caller, svc in local.services : {
      for callee in svc.callees : "${caller}-to-${callee}" => { caller = caller, callee = callee }
    }
  ]...)
}

resource "aws_vpc_security_group_egress_rule" "service_to_service" {
  for_each = local.service_edges

  security_group_id            = aws_security_group.service[each.value.caller].id
  description                  = "To ${each.value.callee}"
  referenced_security_group_id = aws_security_group.service[each.value.callee].id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_ingress_rule" "service_from_service" {
  for_each = local.service_edges

  security_group_id            = aws_security_group.service[each.value.callee].id
  description                  = "From ${each.value.caller}"
  referenced_security_group_id = aws_security_group.service[each.value.caller].id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

# --- Tasks -> AWS APIs ------------------------------------------------------------

resource "aws_vpc_security_group_egress_rule" "service_to_endpoints" {
  for_each = local.services

  security_group_id            = aws_security_group.service[each.key].id
  description                  = "AWS APIs through interface endpoints"
  referenced_security_group_id = local.platform.endpoint_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_egress_rule" "service_to_s3" {
  for_each = local.services

  security_group_id = aws_security_group.service[each.key].id
  description       = "Image layers from S3 (gateway endpoint)"
  prefix_list_id    = local.platform.s3_prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "cart_to_dynamodb" {
  security_group_id = aws_security_group.service["cart"].id
  description       = "Carts table (gateway endpoint)"
  prefix_list_id    = local.platform.dynamodb_prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# --- Tasks -> data stores ---------------------------------------------------------

locals {
  data_paths = {
    catalog-db     = { client = "catalog", port = 3306 }
    orders-db      = { client = "orders", port = 5432 }
    checkout-cache = { client = "checkout", port = 6379 }
  }
}

resource "aws_vpc_security_group_egress_rule" "service_to_data" {
  for_each = local.data_paths

  security_group_id            = aws_security_group.service[each.value.client].id
  description                  = "To ${each.key}"
  referenced_security_group_id = aws_security_group.data[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "data_from_service" {
  for_each = local.data_paths

  security_group_id            = aws_security_group.data[each.key].id
  description                  = "From ${each.value.client}"
  referenced_security_group_id = aws_security_group.service[each.value.client].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
