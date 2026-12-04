# ---------- Bucket de uploads (origem dos eventos) ----------
resource "aws_s3_bucket" "uploads" {
  bucket_prefix = "${local.name}-uploads-"
  force_destroy = var.env != "prod"
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = aws_s3_bucket.uploads.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Aceito: SSE-S3 já criptografa em repouso; KMS próprio custaria US$ 1/mês.
#trivy:ignore:AWS-0132
resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  lambda_function {
    lambda_function_arn = aws_lambda_function.this["publisher"].arn
    events              = ["s3:ObjectCreated:*"]
  }
  depends_on = [aws_lambda_permission.s3]
}

# ---------- Tabelas ----------
resource "aws_dynamodb_table" "catalogo" {
  name                        = "${local.name}-catalogo"
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "key"
  deletion_protection_enabled = var.env == "prod"

  attribute {
    name = "key"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "auditoria" {
  name                        = "${local.name}-auditoria"
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "event_id"
  range_key                   = "event_time"
  deletion_protection_enabled = var.env == "prod"

  attribute {
    name = "event_id"
    type = "S"
  }
  attribute {
    name = "event_time"
    type = "S"
  }
  attribute {
    name = "key"
    type = "S"
  }

  # "Qual o histórico do arquivo X?" sem ler a tabela inteira.
  global_secondary_index {
    name            = "por_arquivo"
    projection_type = "ALL"
    key_schema {
      attribute_name = "key"
      key_type       = "HASH"
    }
    key_schema {
      attribute_name = "event_time"
      key_type       = "RANGE"
    }
  }

  point_in_time_recovery {
    enabled = true
  }
}
