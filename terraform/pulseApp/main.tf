terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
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

#data "aws_caller_identity" "current" {}

resource "aws_dynamodb_table" "check" {
  #checkov:skip=CKV_AWS_119:Default AWS-owned encryption is enough; data is public URLs and status codes, and a CMK costs ~1 USD/month
  #checkov:skip=CKV_AWS_28:Data is regenerated every 5 minutes and expires via TTL, so backups add no value
  #checkov:skip=CKV2_AWS_16:Load is fixed and predictable; autoscaling could exceed the Always Free capacity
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

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }
}

resource "aws_iam_role" "checker" {
  name = "pulse_checker_role"

  # Terraform's "jsonencode" function converts a
  # Terraform expression result to valid JSON syntax.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      },
    ]
  })
}

resource "aws_iam_role_policy" "write_checks" {
  name = "pulse-write-checks"
  role = aws_iam_role.checker.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "dynamodb:PutItem"
        Resource = aws_dynamodb_table.check.arn
      }
    ]
  })
}

data "aws_iam_policy" "lambda_basic" {
  name = "AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "logs" {
  role       = aws_iam_role.checker.name
  policy_arn = data.aws_iam_policy.lambda_basic.arn
}


data "aws_iam_policy" "xray" {
  name = "AWSXRayDaemonWriteAccess"
}

resource "aws_iam_role_policy_attachment" "xray" {
  role       = aws_iam_role.checker.name
  policy_arn = data.aws_iam_policy.xray.arn
}

data "archive_file" "checker" {
  type        = "zip"
  source_file = "${path.module}/../../lambda/checker/handler.py"
  output_path = "${path.module}/build/checker.zip"
}

variable "urls" {
  description = "Websites for pulse to check"
  type        = list(string)
  default = [
    "https://main.dcp0uytmjyiut.amplifyapp.com",
    "https://www.google.com",
  ]
}

resource "aws_cloudwatch_log_group" "pulse_log" {
  #checkov:skip=CKV_AWS_158:Logs hold no sensitive data; a CMK costs ~1 USD/month
  #checkov:skip=CKV_AWS_338:7-day retention is deliberate: logs are for debugging, history lives in DynamoDB
  name              = "/aws/lambda/pulse-checker-log"
  retention_in_days = 7
  tags = {
    Environment = "Dev"
  }
}


resource "aws_lambda_function" "checker" {
  #checkov:skip=CKV_AWS_117:Needs public internet; a VPC would need a NAT gateway (~30 EUR/month) for no benefit
  #checkov:skip=CKV_AWS_117:Must reach the public internet; a VPC would need a NAT gateway (~30 EUR/month) for no benefit
  #checkov:skip=CKV_AWS_173:Env vars hold a table name and public URLs, no secrets
  #checkov:skip=CKV_AWS_116:A missed run is harmless; the next one follows 5 minutes later
  #checkov:skip=CKV_AWS_272:Single developer deploying from their own repo; signing overhead outweighs the benefit
  function_name = "pulse-checker"
  role          = aws_iam_role.checker.arn
  handler       = "handler.handler"
  runtime       = "python3.13"
  timeout       = 60
  memory_size   = 128
  #checkov:skip=CKV_AWS_115:Account concurrency limit is 10 and AWS requires 10 unreserved, so no reservation is possible

  filename         = data.archive_file.checker.output_path
  source_code_hash = data.archive_file.checker.output_base64sha256

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      TABLE_NAME     = aws_dynamodb_table.check.name
      URLS           = join(",", var.urls)
      RETENTION_DAYS = var.retention_days
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.pulse_log.name
  }
}

resource "aws_iam_role" "scheduler" {
  name = "pulse_scheduler_role"

  # Terraform's "jsonencode" function converts a
  # Terraform expression result to valid JSON syntax.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "scheduler.amazonaws.com"
        }
      },
    ]
  })
}

resource "aws_iam_role_policy" "invoke_checker" {
  name = "pulse-invoke-checker"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "Lambda:InvokeFunction"
        Resource = aws_lambda_function.checker.arn
      }
    ]
  })
}


resource "aws_scheduler_schedule" "every_5_min" {
  #checkov:skip=CKV_AWS_297:Schedule holds no sensitive data; a CMK costs ~1 USD/month
  name                = "pulse-every-5-min"
  schedule_expression = var.schedule_expression

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.checker.arn # WHAT to ring: the Lambda's ARN
    role_arn = aws_iam_role.scheduler.arn      # WHICH badge the scheduler wears: Block A's ARN
  }
}
