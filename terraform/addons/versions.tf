terraform {
  required_version = ">= 1.11.0"
  backend "s3" {}
  required_providers {
    aws  = { source = "hashicorp/aws", version = "~> 6.0" }
    helm = { source = "hashicorp/helm", version = "~> 2.17" }
  }
}
variable "region" { default = "us-east-1" }
variable "account_id" { type = string }
locals { tags = { Project = "SolidaryTech", Environment = "Production", CostCenter = "NGO-Core" } }
provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  default_tags { tags = local.tags }
}
