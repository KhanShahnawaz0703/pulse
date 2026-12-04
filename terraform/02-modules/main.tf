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
    key          = "modules-demo/terraform.tfstate"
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

module "logs" {
  source      = "../modules/secure-bucket"
  bucket_name = "pulse-logs-${data.aws_caller_identity.current.account_id}"
}

module "backup" {
  source      = "../modules/secure-bucket"
  bucket_name = "pulse-backup-${data.aws_caller_identity.current.account_id}"
}

output "logs_bucket_arn" {
  value = module.logs.bucket_arn
}

output "backup_bucket_arn" {
  value = module.backup.bucket_arn
}
