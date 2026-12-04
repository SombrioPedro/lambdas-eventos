# Os sinais vitais de um sistema com filas: mensagem parada na DLQ (falhou de vez) e
# fila atrasada (os consumidores não estão dando conta). Nenhum dos dois gera erro 500.

# Sem KMS: os alarmes do CloudWatch não publicam em tópico com a chave gerenciada da AWS.
#trivy:ignore:AWS-0095
resource "aws_sns_topic" "alertas" {
  name = "${local.name}-alertas"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alertas.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  # nome => [namespace, métrica, dimensões, estatística, limite, descrição]
  alarmes = merge(
    { for f, q in aws_sqs_queue.dlq : "${f}-dlq" => [
      "AWS/SQS", "ApproximateNumberOfMessagesVisible", tomap({ QueueName = q.name }), "Maximum", 1,
      "Mensagem na DLQ de ${f}: falhou ${local.tentativas} vezes e precisa de análise."
    ] },
    { "publisher-falhas" = [
      "AWS/SQS", "ApproximateNumberOfMessagesVisible", tomap({ QueueName = aws_sqs_queue.publisher_falhas.name }), "Maximum", 1,
      "Evento do S3 que o publisher não conseguiu publicar no SNS."
    ] },
    { for f, q in aws_sqs_queue.fila : "${f}-atrasada" => [
      "AWS/SQS", "ApproximateAgeOfOldestMessage", tomap({ QueueName = q.name }), "Maximum", 300,
      "Mensagem mais antiga da fila ${f} esperando há mais de 5 minutos."
    ] },
    { for f, fn in aws_lambda_function.this : "${replace(f, "_", "-")}-erros" => [
      "AWS/Lambda", "Errors", tomap({ FunctionName = fn.function_name }), "Sum", 1,
      "A Lambda ${f} lançou erro (exceção ou timeout)."
    ] },
  )
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each            = local.alarmes
  alarm_name          = "${local.name}-${each.key}"
  namespace           = each.value[0]
  metric_name         = each.value[1]
  dimensions          = each.value[2]
  statistic           = each.value[3]
  threshold           = each.value[4]
  alarm_description   = each.value[5]
  comparison_operator = "GreaterThanOrEqualToThreshold"
  period              = 60
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]
}
