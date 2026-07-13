variable "project_name" { type = string }
variable "environment" { type = string }
variable "cors_allowed_origins" {
  type    = list(string)
  default = ["*"]
}

resource "aws_s3_bucket" "poc" {
  bucket = "${var.project_name}-${var.environment}-poc"
  tags   = { Name = "${var.project_name}-${var.environment}-poc" }
  lifecycle { prevent_destroy = true }
}

resource "aws_s3_bucket_versioning" "poc" {
  bucket = aws_s3_bucket.poc.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "poc" {
  bucket = aws_s3_bucket.poc.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "poc" {
  bucket = aws_s3_bucket.poc.id
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration { noncurrent_days = 7 }
  }
}

resource "aws_s3_bucket_public_access_block" "poc" {
  bucket                  = aws_s3_bucket.poc.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Bucket policy: deny non-HTTPS requests (enforce encryption in transit)
data "aws_iam_policy_document" "poc_bucket_policy" {
  statement {
    sid    = "DenyNonHTTPS"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.poc.arn,
      "${aws_s3_bucket.poc.arn}/*",
    ]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "poc" {
  bucket = aws_s3_bucket.poc.id
  policy = data.aws_iam_policy_document.poc_bucket_policy.json
}

resource "aws_s3_bucket_cors_configuration" "poc" {
  bucket = aws_s3_bucket.poc.id
  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["GET", "PUT", "POST"]
    allowed_origins = var.cors_allowed_origins
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

output "bucket_id" { value = aws_s3_bucket.poc.id }
output "bucket_arn" { value = aws_s3_bucket.poc.arn }
output "bucket_name" { value = aws_s3_bucket.poc.bucket }
