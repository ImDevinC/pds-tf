provider "aws" {
  region = "us-west-1"
  default_tags {
    tags = {
      project = "pds"
    }
  }
}

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.75.0"
    }
  }

  required_version = "= 1.15.9"

  backend "s3" {
    bucket       = "imdevinc-tf-storage"
    region       = "us-west-1"
    key          = "pds"
    use_lockfile = true
  }
}
