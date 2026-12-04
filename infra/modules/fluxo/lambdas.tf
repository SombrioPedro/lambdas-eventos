locals {
  leitura_fila = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]

  # Cada Lambda: variáveis de ambiente, fila que consome (se houver) e o que pode fazer.
  funcoes = {
    publisher = {
      env  = tomap({ SNS_TOPIC_ARN = aws_sns_topic.arquivos.arn })
      fila = null
      permissoes = [
        { Action = ["sns:Publish"], Resource = [aws_sns_topic.arquivos.arn] },
        { Action = ["sqs:SendMessage"], Resource = [aws_sqs_queue.publisher_falhas.arn] },
      ]
    }
    consumer_arquivos = {
      env  = tomap({ TABLE_NAME = aws_dynamodb_table.catalogo.name })
      fila = "catalogo"
      permissoes = [
        { Action = local.leitura_fila, Resource = [aws_sqs_queue.fila["catalogo"].arn] },
        { Action = ["dynamodb:PutItem"], Resource = [aws_dynamodb_table.catalogo.arn] },
      ]
    }
    consumer_auditoria = {
      env  = tomap({ TABLE_NAME = aws_dynamodb_table.auditoria.name })
      fila = "auditoria"
      permissoes = [
        { Action = local.leitura_fila, Resource = [aws_sqs_queue.fila["auditoria"].arn] },
        { Action = ["dynamodb:PutItem"], Resource = [aws_dynamodb_table.auditoria.arn] },
      ]
    }
  }
}

# Pacote de cada Lambda: o código dela + o módulo comum na raiz do zip.
data "archive_file" "lambda" {
  for_each    = local.funcoes
  type        = "zip"
  output_path = "${path.module}/build/${var.env}-${each.key}.zip"

  source {
    content  = file("${local.codigo}/${each.key}/lambda_function.py")
    filename = "lambda_function.py"
  }
  source {
    content  = file("${local.codigo}/comum/comum.py")
    filename = "comum.py"
  }
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  for_each           = local.funcoes
  name               = "${local.name}-${replace(each.key, "_", "-")}-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy_attachment" "logs" {
  for_each   = local.funcoes
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda" {
  for_each = local.funcoes
  name     = "permissoes"
  role     = aws_iam_role.lambda[each.key].id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [for p in each.value.permissoes : merge(p, { Effect = "Allow" })]
  })
}

resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.funcoes
  name              = "/aws/lambda/${local.name}-${replace(each.key, "_", "-")}"
  retention_in_days = 14
}

resource "aws_lambda_function" "this" {
  for_each         = local.funcoes
  function_name    = "${local.name}-${replace(each.key, "_", "-")}"
  role             = aws_iam_role.lambda[each.key].arn
  runtime          = "python3.14"
  handler          = "lambda_function.lambda_handler"
  filename         = data.archive_file.lambda[each.key].output_path
  source_code_hash = data.archive_file.lambda[each.key].output_base64sha256 # código mudou = deploy
  timeout          = local.timeout_s
  memory_size      = 256

  environment {
    variables = each.value.env
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy_attachment.logs]
}

# ---------- Ligações ----------
resource "aws_lambda_permission" "s3" {
  statement_id   = "PermitirS3"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.this["publisher"].function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.uploads.arn
  source_account = data.aws_caller_identity.current.account_id # só o bucket desta conta
}

data "aws_caller_identity" "current" {}

# O S3 chama o publisher de forma assíncrona: depois de 2 novas tentativas, o evento
# vai para a fila de falhas em vez de se perder.
resource "aws_lambda_function_event_invoke_config" "publisher" {
  function_name          = aws_lambda_function.this["publisher"].function_name
  maximum_retry_attempts = 2
  destination_config {
    on_failure {
      destination = aws_sqs_queue.publisher_falhas.arn
    }
  }
}

resource "aws_lambda_event_source_mapping" "fila" {
  for_each                = { for k, v in local.funcoes : k => v if v.fila != null }
  event_source_arn        = aws_sqs_queue.fila[each.value.fila].arn
  function_name           = aws_lambda_function.this[each.key].arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"] # só as mensagens com falha voltam
}
