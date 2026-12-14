terraform {
  required_version = ">= 1.10"
  # Part 2: uncomment the line below to store state in S3.
  # Settings come from backend.hcl. See backend.hcl.example.
  #backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.4"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "aws-domain-email"
      ManagedBy = "terraform"
    }
  }
}