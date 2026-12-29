resource "aws_s3_bucket" "state" { bucket = "solidarytech-fiap5-${var.account_id}-${var.region}" }
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.project.arn
    }
  }
}
resource "aws_s3_bucket_policy" "tls" {
  bucket = aws_s3_bucket.state.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Deny", Principal = "*", Action = "s3:*", Resource = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"], Condition = { Bool = { "aws:SecureTransport" = "false" } } }] })
}
output "bucket" { value = aws_s3_bucket.state.id }
output "state_key_arn" { value = aws_kms_key.project.arn }
resource "aws_kms_key" "project" {
  description             = "SolidaryTech bootstrap"
  enable_key_rotation     = true
  deletion_window_in_days = 10
}
# O orçamento fica no bootstrap porque precisa sobreviver ao destroy da plataforma.
variable "budget_email" {
  description = "Destinatário dos alertas de custo. Nulo não cria o orçamento."
  type        = string
  default     = null
}
variable "budget_limit" {
  description = "Limite mensal em dólares"
  type        = number
  default     = 50
}
resource "aws_budgets_budget" "month" {
  count        = var.budget_email == null ? 0 : 1
  name         = "solidarytech-fiap5"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_limit)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  dynamic "notification" {
    for_each = { ACTUAL = 50, FORECASTED = 100 }
    content {
      comparison_operator        = "GREATER_THAN"
      notification_type          = notification.key
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      subscriber_email_addresses = [var.budget_email]
    }
  }
}
