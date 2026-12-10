output "url" {
  description = "Storefront URL."
  value       = "https://${local.platform.domain_name}"
}

output "cluster_name" {
  description = "ECS cluster."
  value       = aws_ecs_cluster.this.name
}

output "service_names" {
  description = "ECS services."
  value       = [for s in local.service_modules : s.service_name]
}

output "load_balancer_dns_name" {
  description = "ALB DNS name (the URL is an alias to it)."
  value       = aws_lb.this.dns_name
}

output "orders_events_queue_url" {
  description = "Queue orders publishes to."
  value       = aws_sqs_queue.orders_events.url
}
