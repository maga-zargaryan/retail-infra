aws_region  = "eu-west-1"
environment = "prod"

# Promoted from dev by PR once a version has been tested there.
service_versions = {
  ui       = "1.0.0"
  catalog  = "1.0.0"
  cart     = "1.0.0"
  checkout = "1.0.0"
  orders   = "1.0.0"
}

# Two tasks per service, spread over two AZs.
service_sizing = {
  ui       = { cpu = 512, memory = 1024, desired_count = 2, max_count = 4 }
  catalog  = { cpu = 256, memory = 512, desired_count = 2, max_count = 4 }
  cart     = { cpu = 512, memory = 1024, desired_count = 2, max_count = 4 }
  checkout = { cpu = 256, memory = 512, desired_count = 2, max_count = 4 }
  orders   = { cpu = 512, memory = 1024, desired_count = 2, max_count = 4 }
}

database = {
  instance_class          = "db.t4g.small"
  allocated_storage       = 20
  max_allocated_storage   = 100
  multi_az                = true
  backup_retention_period = 7
}

# Primary + replica with automatic failover.
cache = {
  node_type          = "cache.t4g.small"
  num_cache_clusters = 2
}

# This project destroys prod after each test, so data protection stays off.
# A long-lived production would set protect_data = true.
protect_data       = false
enable_waf         = true
container_insights = "enhanced"

log_retention_in_days     = 30
alb_log_retention_in_days = 30
