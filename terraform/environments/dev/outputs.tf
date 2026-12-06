output "url" {
  description = "Storefront URL."
  value       = module.workload.url
}

output "cluster_name" {
  description = "ECS cluster."
  value       = module.workload.cluster_name
}

output "service_names" {
  description = "ECS services."
  value       = module.workload.service_names
}

output "orders_events_queue_url" {
  description = "Queue orders publishes to."
  value       = module.workload.orders_events_queue_url
}
