variable "prefix" { type = string }
variable "backup_retention_days" { type = number }

data "aws_caller_identity" "this" {}
data "aws_elb_service_account" "this" {}

# ---------- ECR ----------
resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}/app"
  image_tag_mutability = "IMMUTABLE" # тег = git SHA, перезаписать нельзя
  force_delete         = true
  image_scanning_configuration {
    scan_on_push = true # встроенный сканер реестра (требование задания)
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

# ---------- бакет данных: вложения + бэкапы БД ----------
# Learner Lab: SCP запрещает s3:GetBucketObjectLockConfiguration, а resource "aws_s3_bucket"
# читает эту настройку и падает. Поэтому бакеты создаёт infra/bootstrap-state.sh,
# а Terraform берёт их как data source и управляет всеми их настройками ниже.
data "aws_s3_bucket" "data" {
  bucket = "${var.prefix}-data"
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = data.aws_s3_bucket.data.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = data.aws_s3_bucket.data.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = data.aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket     = data.aws_s3_bucket.data.id
  depends_on = [aws_s3_bucket_versioning.data]

  rule {
    id     = "attachments-to-standard-ia"
    status = "Enabled"
    filter { prefix = "items/" }
    transition {
      days          = 30
      storage_class = "STANDARD_IA" # старые вложения в дешёвый класс
    }
    noncurrent_version_expiration { noncurrent_days = 30 }
  }

  rule {
    id     = "db-backups-retention-${var.backup_retention_days}d"
    status = "Enabled"
    filter { prefix = "backups/" }
    expiration { days = var.backup_retention_days }
    noncurrent_version_expiration { noncurrent_days = 1 }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

# ---------- бакет access-логов ALB (нужен для трассировки request_id) ----------
data "aws_s3_bucket" "alb_logs" {
  bucket = "${var.prefix}-alb-logs"
}

resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  bucket = data.aws_s3_bucket.alb_logs.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" } # ALB пишет только в SSE-S3
  }
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  bucket                  = data.aws_s3_bucket.alb_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = data.aws_s3_bucket.alb_logs.id
  rule {
    id     = "expire-alb-logs"
    status = "Enabled"
    filter {}
    expiration { days = var.backup_retention_days }
  }
}

resource "aws_s3_bucket_policy" "alb_logs" {
  bucket = data.aws_s3_bucket.alb_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowELBLogDelivery"
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.this.arn }
      Action    = "s3:PutObject"
      Resource  = "${data.aws_s3_bucket.alb_logs.arn}/alb/AWSLogs/${data.aws_caller_identity.this.account_id}/*"
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.alb_logs]
}

output "data_bucket" { value = data.aws_s3_bucket.data.bucket }
output "data_bucket_arn" { value = data.aws_s3_bucket.data.arn }
output "alb_logs_bucket" { value = data.aws_s3_bucket.alb_logs.bucket }
output "ecr_repository_url" { value = aws_ecr_repository.app.repository_url }
output "ecr_repository_arn" { value = aws_ecr_repository.app.arn }
