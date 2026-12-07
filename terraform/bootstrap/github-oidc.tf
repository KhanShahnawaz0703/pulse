resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "github_ci" {
  name = "pulse-github-ci"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRoleWithWebIdentity" # B1
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn # B2
        }
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = "repo:KhanShahnawaz0703@84434524/pulse@1440962059:*" # B3
          }
        }
      }
    ]
  })
}

resource "aws_iam_role" "github_apply" {
  name = "pulse-github-apply"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRoleWithWebIdentity" # B1
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn # B2
        }
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "repo:KhanShahnawaz0703@84434524/pulse@1440962059:environment:production"
          }
        }
      }
    ]
  })
}

data "aws_iam_policy" "readonly" {
  name = "ReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "github_ci_readonly" {
  role       = aws_iam_role.github_ci.name
  policy_arn = data.aws_iam_policy.readonly.arn
}

data "aws_iam_policy" "poweruseraccess" {
  name = "PowerUserAccess"
}

resource "aws_iam_role_policy_attachment" "github_ci_poweraccess" {
  role       = aws_iam_role.github_apply.name
  policy_arn = data.aws_iam_policy.poweruseraccess.arn
}


resource "aws_iam_role_policy" "github_ci_lock" {
  name = "pulse-github-ci-lock"
  role = aws_iam_role.github_ci.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.state.arn}/*.tflock"
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_apply_iam" {
  #checkov:skip=CKV_AWS_355:Read-only IAM Get/List is needed by the data "aws_iam_policy" lookups; ListPolicies only supports "*". No write action uses "*"
  name = "pulse-github-apply-iam"
  role = aws_iam_role.github_apply.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "iam:*Role*"
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/pulse*"
      },
      {
        Effect   = "Allow"
        Action   = ["iam:*Get*", "iam:*List*"]
        Resource = "*"
      }
    ]
  })
}

output "github_ci_role_arn" {
  value = aws_iam_role.github_ci.arn
}

output "github_apply_role_arn" {
  value = aws_iam_role.github_apply.arn
}
