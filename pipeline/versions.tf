terraform {
  required_version = ">= 1.10"

  # Same bucket as the main project, different key.
  # See Part 2 in the README for the init command.
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "aws-domain-email"
      ManagedBy = "terraform"
      Stack     = "pipeline"
    }
  }
}