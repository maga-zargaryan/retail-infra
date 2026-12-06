terraform {
  required_version = "~> 1.15.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.67"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "retail-store"
      Environment = var.environment
      Layer       = "workload"
      Repository  = "retail-infra"
      ManagedBy   = "terraform"
    }
  }
}
