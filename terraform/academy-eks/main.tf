variable "run_id" {
  type = string
  validation {
    condition     = can(regex("^[a-f0-9]{8}$", var.run_id))
    error_message = "Use oito caracteres hexadecimais."
  }
}
locals {
  prefix = "solidary-f5-${var.run_id}"
  azs    = ["us-east-1a", "us-east-1b"]
}
resource "aws_vpc" "lab" {
  cidr_block           = "10.84.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = local.prefix }
}
resource "aws_subnet" "lab" {
  count             = 6
  vpc_id            = aws_vpc.lab.id
  availability_zone = local.azs[count.index % 2]
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, count.index)
  tags              = merge({ Name = "${local.prefix}-${count.index}" }, count.index < 2 ? { "kubernetes.io/role/elb" = "1" } : {})
}
resource "aws_internet_gateway" "lab" { vpc_id = aws_vpc.lab.id }
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
}
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.lab[count.index].id
  route_table_id = aws_route_table.public.id
}
resource "aws_sqs_queue" "events" {
  name                    = "${local.prefix}-donations"
  sqs_managed_sse_enabled = true
}
resource "aws_dynamodb_table" "volunteers" {
  name         = "${local.prefix}-volunteers"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "volunteer_id"
  attribute {
    name = "volunteer_id"
    type = "S"
  }
}
resource "aws_ecr_repository" "images" {
  for_each             = toset(["ngo", "donation", "volunteer"])
  name                 = "${local.prefix}/${each.key}"
  force_delete         = true
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration { scan_on_push = true }
}
resource "aws_db_subnet_group" "lab" {
  name       = local.prefix
  subnet_ids = [aws_subnet.lab[4].id, aws_subnet.lab[5].id]
}
output "queue" { value = aws_sqs_queue.events.url }
output "table" { value = aws_dynamodb_table.volunteers.name }
output "network" { value = aws_vpc.lab.id }
