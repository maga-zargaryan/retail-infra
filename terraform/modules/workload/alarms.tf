resource "aws_sns_topic" "alerts" {
  name              = "${local.name}-alerts"
  kms_master_key_id = local.kms_key_arn
}

resource "aws_sns_topic_subscription" "email" {
  # An empty value (secret not available to the job) means no subscription.
  count = nonsensitive(try(length(var.alert_email), 0) > 0) ? 1 : 0

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  alb_dimensions = { LoadBalancer = aws_lb.this.arn_suffix }

  alarms = merge(
    {
      alb-5xx = {
        description = "Load balancer returned 5xx (no healthy ui task?)"
        namespace   = "AWS/ApplicationELB", metric = "HTTPCode_ELB_5XX_Count", statistic = "Sum"
        comparison  = "GreaterThanThreshold", threshold = 10, dimensions = local.alb_dimensions
      }
      ui-5xx = {
        description = "ui returned 5xx"
        namespace   = "AWS/ApplicationELB", metric = "HTTPCode_Target_5XX_Count", statistic = "Sum"
        comparison  = "GreaterThanThreshold", threshold = 10, dimensions = local.alb_dimensions
      }
      ui-latency = {
        description = "Average response time above 2 s"
        namespace   = "AWS/ApplicationELB", metric = "TargetResponseTime", statistic = "Average"
        comparison  = "GreaterThanThreshold", threshold = 2, dimensions = local.alb_dimensions
      }
      ui-unhealthy = {
        description = "Unhealthy ui targets"
        namespace   = "AWS/ApplicationELB", metric = "UnHealthyHostCount", statistic = "Maximum"
        comparison  = "GreaterThanThreshold", threshold = 0
        dimensions  = merge(local.alb_dimensions, { TargetGroup = aws_lb_target_group.ui.arn_suffix })
      }
      orders-events-dlq = {
        description = "Order events failed delivery"
        namespace   = "AWS/SQS", metric = "ApproximateNumberOfMessagesVisible", statistic = "Maximum"
        comparison  = "GreaterThanThreshold", threshold = 0, dimensions = { QueueName = aws_sqs_queue.orders_events_dlq.name }
      }
      checkout-cache-cpu = {
        description = "Valkey engine CPU above 80%"
        namespace   = "AWS/ElastiCache", metric = "EngineCPUUtilization", statistic = "Average"
        comparison  = "GreaterThanThreshold", threshold = 80
        dimensions  = { ReplicationGroupId = aws_elasticache_replication_group.checkout.id }
      }
    },
    merge([for svc in keys(local.services) : {
      "${svc}-cpu" = {
        description = "${svc} CPU above 85% (autoscaling at its limit?)"
        namespace   = "AWS/ECS", metric = "CPUUtilization", statistic = "Average"
        comparison  = "GreaterThanThreshold", threshold = 85
        dimensions  = { ClusterName = aws_ecs_cluster.this.name, ServiceName = local.service_modules[svc].service_name }
      }
      "${svc}-memory" = {
        description = "${svc} memory above 85%"
        namespace   = "AWS/ECS", metric = "MemoryUtilization", statistic = "Average"
        comparison  = "GreaterThanThreshold", threshold = 85
        dimensions  = { ClusterName = aws_ecs_cluster.this.name, ServiceName = local.service_modules[svc].service_name }
      }
    }]...),
    merge([for db, instance in aws_db_instance.this : {
      "${db}-db-cpu" = {
        description = "${db} database CPU above 80%"
        namespace   = "AWS/RDS", metric = "CPUUtilization", statistic = "Average"
        comparison  = "GreaterThanThreshold", threshold = 80, dimensions = { DBInstanceIdentifier = instance.identifier }
      }
      "${db}-db-storage" = {
        description = "${db} database free storage below 2 GiB"
        namespace   = "AWS/RDS", metric = "FreeStorageSpace", statistic = "Minimum"
        comparison  = "LessThanThreshold", threshold = 2147483648, dimensions = { DBInstanceIdentifier = instance.identifier }
      }
    }]...),
  )
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarms

  alarm_name          = "${local.name}-${each.key}"
  alarm_description   = each.value.description
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  statistic           = each.value.statistic
  comparison_operator = each.value.comparison
  threshold           = each.value.threshold
  dimensions          = each.value.dimensions
  period              = 300
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}
