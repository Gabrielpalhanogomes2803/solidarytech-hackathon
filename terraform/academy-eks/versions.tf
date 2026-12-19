terraform {
  required_version = ">= 1.11.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }

  }
}
variable "account_id" { type = string }
locals { tags = { Project = "SolidaryTech", Environment = "Production", CostCenter = "NGO-Core" } }
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.account_id]
  default_tags { tags = local.tags }
}
