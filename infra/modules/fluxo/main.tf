terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

variable "env" {
  description = "Ambiente: homolog ou prod."
  type        = string
  validation {
    condition     = contains(["homolog", "prod"], var.env)
    error_message = "env deve ser homolog ou prod."
  }
}

variable "alert_email" {
  description = "E-mail que recebe os alarmes. Vazio = sem assinatura de e-mail."
  type        = string
  default     = ""
}

locals {
  name   = "pedros-eventos-${var.env}"
  codigo = "${path.module}/../../../lambdas"

  # Timeout das Lambdas e visibilidade das filas andam juntos: a AWS recomenda que a
  # mensagem fique invisível por 6x o timeout, para não ser entregue de novo no meio.
  timeout_s      = 30
  visibilidade_s = 6 * local.timeout_s
  tentativas     = 3 # entregas de uma mensagem antes de ir para a DLQ
}
