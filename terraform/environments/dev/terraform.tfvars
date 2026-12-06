aws_region  = "eu-west-1"
environment = "dev"

# Release pins: bump one line (after `git tag <service>/vX.Y.Z` in retail-app) to
# redeploy that service only. Promote to prod with the same change in prod/.
service_versions = {
  ui       = "1.0.0"
  catalog  = "1.0.0"
  cart     = "1.0.0"
  checkout = "1.0.0"
  orders   = "1.0.0"
}

service_sizing = {
  ui       = { cpu = 512, memory = 1024, desired_count = 1, max_count = 2 }
  catalog  = { cpu = 256, memory = 512, desired_count = 1, max_count = 2 }
  cart     = { cpu = 512, memory = 1024, desired_count = 1, max_count = 2 }
  checkout = { cpu = 256, memory = 512, desired_count = 1, max_count = 2 }
  orders   = { cpu = 512, memory = 1024, desired_count = 1, max_count = 2 }
}

database = {
  instance_class          = "db.t4g.micro"
  allocated_storage       = 20
  max_allocated_storage   = 50
  multi_az                = false
  backup_retention_period = 1
}

cache = {
  node_type          = "cache.t4g.micro"
  num_cache_clusters = 1
}

# Built for a test and destroyed straight after.
protect_data       = false
enable_waf         = false
container_insights = "enabled"

log_retention_in_days     = 7
alb_log_retention_in_days = 7
