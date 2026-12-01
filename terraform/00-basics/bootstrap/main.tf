terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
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

resource "aws_s3_bucket" "state" {
  bucket = "pulse-tfstate-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name        = "tfstate bucket"
    Environment = "Dev"
  }
}

output "state_bucket_name" {
  value = aws_s3_bucket.state.bucket
}


