output "service_name" {
  description = "ECS service name."
  value       = aws_ecs_service.this.name
}

output "task_role_arn" {
  description = "Application role."
  value       = aws_iam_role.task.arn
}

output "log_group_name" {
  description = "Container log group."
  value       = aws_cloudwatch_log_group.this.name
}
