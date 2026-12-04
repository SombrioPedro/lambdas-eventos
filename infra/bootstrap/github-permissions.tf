# O que a pipeline pode fazer na conta. A conta é COMPARTILHADA com a turma: tudo fica
# preso a recursos "pedros-eventos-*". Os curingas por serviço valem só para esses recursos.
#trivy:ignore:AWS-0057
data "aws_iam_policy_document" "github_deploy" {
  statement {
    sid       = "Identidade"
    actions   = ["sts:GetCallerIdentity"]
    resources = ["*"]
  }

  statement {
    sid       = "StateDoTerraform"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]
  }

  statement {
    sid = "BucketDeUploads"
    actions = [
      "s3:CreateBucket", "s3:DeleteBucket", "s3:DeleteBucketPolicy",
      "s3:Get*", "s3:List*", "s3:Put*", "s3:DeleteObject", "s3:DeleteObjectVersion",
    ]
    resources = [
      "arn:aws:s3:::${local.prefix}-*-uploads-*",
      "arn:aws:s3:::${local.prefix}-*-uploads-*/*",
    ]
  }

  statement {
    sid       = "TopicosSNS"
    actions   = ["sns:*"]
    resources = ["arn:aws:sns:${local.region}:${local.account}:${local.prefix}-*"]
  }

  statement {
    sid       = "FilasSQS"
    actions   = ["sqs:*"]
    resources = ["arn:aws:sqs:${local.region}:${local.account}:${local.prefix}-*"]
  }

  statement {
    sid       = "TabelasDynamoDB"
    actions   = ["dynamodb:*"]
    resources = ["arn:aws:dynamodb:${local.region}:${local.account}:table/${local.prefix}-*"]
  }

  statement {
    sid       = "Lambdas"
    actions   = ["lambda:*"]
    resources = ["arn:aws:lambda:${local.region}:${local.account}:function:${local.prefix}-*"]
  }

  # A ligação fila -> Lambda (event source mapping) tem ID gerado, não nome: não dá para
  # prender ao prefixo. A criação exige apontar para uma função, que já está restrita acima.
  statement {
    sid = "LigacaoFilaLambda"
    actions = [
      "lambda:CreateEventSourceMapping", "lambda:GetEventSourceMapping",
      "lambda:UpdateEventSourceMapping", "lambda:DeleteEventSourceMapping",
      "lambda:ListEventSourceMappings", "lambda:ListTags", "lambda:TagResource",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "Logs"
    actions   = ["logs:*"]
    resources = ["arn:aws:logs:${local.region}:${local.account}:log-group:/aws/lambda/${local.prefix}-*"]
  }

  statement {
    sid       = "LogsListar"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }

  # Papéis das Lambdas: só os terminados em "-lambda" (o papel do GitHub fica de fora:
  # a pipeline não consegue aumentar a própria permissão).
  statement {
    sid = "PapeisDasLambdas"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole", "iam:PutRolePolicy", "iam:GetRolePolicy",
      "iam:DeleteRolePolicy",
    ]
    resources = ["arn:aws:iam::${local.account}:role/${local.prefix}-*-lambda"]
  }

  statement {
    sid       = "PoliticaDeLogsDasLambdas"
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = ["arn:aws:iam::${local.account}:role/${local.prefix}-*-lambda"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"]
    }
  }

  statement {
    sid       = "EntregarPapelParaLambda"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account}:role/${local.prefix}-*-lambda"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  statement {
    sid = "Alarmes"
    actions = [
      "cloudwatch:PutMetricAlarm", "cloudwatch:DeleteAlarms", "cloudwatch:DescribeAlarms",
      "cloudwatch:TagResource", "cloudwatch:UntagResource", "cloudwatch:ListTagsForResource",
    ]
    resources = ["arn:aws:cloudwatch:${local.region}:${local.account}:alarm:${local.prefix}-*"]
  }

  statement {
    sid       = "AlarmesListar"
    actions   = ["cloudwatch:DescribeAlarms"]
    resources = ["*"]
  }
}
