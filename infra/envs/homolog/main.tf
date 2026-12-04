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

  # terraform init -backend-config="bucket=<output tfstate_bucket do bootstrap>"
  backend "s3" {
    key          = "homolog.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    encrypt      = true
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project   = "pedros-eventos"
      Env       = "homolog"
      ManagedBy = "terraform"
    }
  }
}

variable "alert_email" {
  type    = string
  default = ""
}

module "fluxo" {
  source      = "../../modules/fluxo"
  env         = "homolog"
  alert_email = var.alert_email
}

output "fluxo" {
  value = module.fluxo
}
