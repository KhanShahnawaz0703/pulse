terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "pulse-tfstate-699482883215"
    key          = "pulseApp/terraform.tfstate"
    region       = "eu-west-1"
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-1"
  default_tags {
    tags = {
      Project   = "pulse"
      ManagedBy = "terraform"
      Owner     = "Shaan"
    }
  }
}

data "aws_caller_identity" "current" {}

resource "aws_dynamodb_table" "check" {
  name           = "pulse-check"
  billing_mode   = "PROVISIONED"
  read_capacity  = 1
  write_capacity = 1
  hash_key       = "url"
  range_key      = "check_at"

  attribute {
    name = "url"
    type = "S"
  }

  attribute {
    name = "check_at"
    type = "S"
  }

  tags = {
    Name        = "dynamodb-pulse-app"
    Environment = "Dev"
  }
}
