# Run this by hand, once, after your state is in S3.
# It builds the pipeline and takes over the SES receipt rules from the main project.
# The pipeline can deploy the main project, but it can't change anything in here.
# That's on purpose: the pipeline can never give itself more power.

data "aws_caller_identity" "current" {}

data "aws_route53_zone" "this" {
  name         = var.domain
  private_zone = false
}

data "aws_kms_alias" "this" {
  name = "alias/${var.state_name}"
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  slug       = replace(var.domain, ".", "-")
  name       = "${local.slug}-mail"
  kms_arn    = data.aws_kms_alias.this.target_key_arn

  state_bucket_arn = "arn:aws:s3:::${var.state_name}-tfstate-${local.account_id}"

  # Names the main project uses. They have to match main.tf.
  inbound_bucket = "${local.slug}-inbound-mail-${local.account_id}"
  function_name  = "${local.slug}-mail-forwarder"
  smtp_user      = "ses-smtp-${var.mailbox}-${local.slug}"
}

# ---------------------------------------------------------------
# GitHub connection
# Terraform makes it as PENDING. You approve it once in the console.
# ---------------------------------------------------------------

resource "aws_codestarconnections_connection" "github" {
  name          = substr(local.name, 0, 32)
  provider_type = "GitHub"
}

# ---------------------------------------------------------------
# Artifact bucket
# Saved plans can hold your SMTP password, so they're encrypted
# with your KMS key and deleted after 30 days.
# ---------------------------------------------------------------

resource "aws_s3_bucket" "artifacts" {
  bucket        = "${local.name}-pipeline-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_ownership_controls" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = local.kms_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    id     = "expire-artifacts"
    status = "Enabled"
    filter {}
    expiration {
      days = 30
    }
  }
}

data "aws_iam_policy_document" "artifacts" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket     = aws_s3_bucket.artifacts.id
  policy     = data.aws_iam_policy_document.artifacts.json
  depends_on = [aws_s3_bucket_public_access_block.artifacts]
}

# ---------------------------------------------------------------
# Approval email
# You'll get an email from AWS to confirm the subscription.
# ---------------------------------------------------------------

resource "aws_sns_topic" "approval" {
  name = "${local.name}-approval"
}

resource "aws_sns_topic_subscription" "approval" {
  topic_arn = aws_sns_topic.approval.arn
  protocol  = "email"
  endpoint  = var.approval_email
}