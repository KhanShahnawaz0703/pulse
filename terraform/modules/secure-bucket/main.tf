resource "aws_s3_bucket" "this" {
  #checkov:skip=CKV_AWS_145:Default S3 encryption is enabled; a CMK costs ~1 USD/month for non-sensitive data
  #checkov:skip=CKV_AWS_18:Access is IAM-controlled and single-user; access logs would need a second bucket
  #checkov:skip=CKV_AWS_144:Versioning protects against mistakes; replication would double storage cost
  #checkov:skip=CKV2_AWS_62:Nothing consumes upload events; notifications would have no listener
  bucket = var.bucket_name

  tags = {
    Name        = var.bucket_name
    Environment = "Dev"
    Module      = "secure-bucket"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "secure_bucket" { # B1: nickname: match its neighbours
  bucket = aws_s3_bucket.this.id                                   # B2: point at the bucket (".id")

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {} # empty = "apply to every object"

    noncurrent_version_expiration {
      noncurrent_days = 60 # B3: how long to keep old versions
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
