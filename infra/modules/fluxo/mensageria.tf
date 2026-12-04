# ---------- Tópico: fan-out para as duas filas ----------
# Sem KMS: as mensagens só têm metadados do arquivo (nome, tamanho, data).
#trivy:ignore:AWS-0095
resource "aws_sns_topic" "arquivos" {
  name = "${local.name}-arquivos"
}

# ---------- Filas consumidas pelas Lambdas, cada uma com sua DLQ ----------
locals {
  filas = toset(["catalogo", "auditoria"])
}

resource "aws_sqs_queue" "dlq" {
  for_each                  = local.filas
  name                      = "${local.name}-${each.key}-dlq"
  message_retention_seconds = 1209600 # 14 dias para investigar
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "fila" {
  for_each                   = local.filas
  name                       = "${local.name}-${each.key}"
  visibility_timeout_seconds = local.visibilidade_s
  sqs_managed_sse_enabled    = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.key].arn
    maxReceiveCount     = local.tentativas
  })
}

data "aws_iam_policy_document" "sns_para_fila" {
  for_each = local.filas
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.fila[each.key].arn]
    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_sns_topic.arquivos.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "fila" {
  for_each  = local.filas
  queue_url = aws_sqs_queue.fila[each.key].id
  policy    = data.aws_iam_policy_document.sns_para_fila[each.key].json
}

resource "aws_sns_topic_subscription" "fila" {
  for_each             = local.filas
  topic_arn            = aws_sns_topic.arquivos.arn
  protocol             = "sqs"
  endpoint             = aws_sqs_queue.fila[each.key].arn
  raw_message_delivery = true # o corpo da mensagem SQS é o JSON do publisher, sem envelope
}

# Eventos do S3 que o publisher não conseguiu publicar depois das novas tentativas
# automáticas da Lambda: guardados aqui, em vez de perdidos.
resource "aws_sqs_queue" "publisher_falhas" {
  name                      = "${local.name}-publisher-falhas"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}
