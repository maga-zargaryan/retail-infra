terraform {
  backend "s3" {
    bucket       = "retail-tfstate-286325277771-eu-west-1"
    key          = "infra/prod/terraform.tfstate"
    region       = "eu-west-1"
    encrypt      = true
    use_lockfile = true
  }
}
