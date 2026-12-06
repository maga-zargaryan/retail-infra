module "workload" {
  source = "../../modules/workload"

  environment               = var.environment
  service_versions          = var.service_versions
  service_sizing            = var.service_sizing
  database                  = var.database
  cache                     = var.cache
  protect_data              = var.protect_data
  enable_waf                = var.enable_waf
  container_insights        = var.container_insights
  log_retention_in_days     = var.log_retention_in_days
  alb_log_retention_in_days = var.alb_log_retention_in_days
  alert_email               = var.alert_email
}
