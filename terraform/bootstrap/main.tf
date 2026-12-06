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
    key          = "bootstrap/terraform.tfstate"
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

resource "aws_s3_bucket" "state" {
  #checkov:skip=CKV_AWS_145:Default S3 encryption is enabled; a CMK costs ~1 USD/month for non-sensitive data
  #checkov:skip=CKV_AWS_18:Access is IAM-controlled and single-user; access logs would need a second bucket
  #checkov:skip=CKV_AWS_144:Versioning protects against mistakes; replication would double storage cost
  #checkov:skip=CKV2_AWS_62:Nothing consumes upload events; notifications would have no listener
  bucket = "pulse-tfstate-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name        = "tfstate bucket"
    Environment = "Dev"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

output "state_bucket_name" {
  value = aws_s3_bucket.state.bucket
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
