variable "admin_ip" {
  type = string
  validation {
    condition     = can(cidrnetmask("${var.admin_ip}/32"))
    error_message = "IPv4 de origem obrigatório."
  }
}
variable "cluster_role" { type = string }
variable "node_role" { type = string }
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.lab[0].id
  depends_on    = [aws_internet_gateway.lab]
}
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
}
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.lab[count.index + 2].id
  route_table_id = aws_route_table.private.id
}
# EKS 1.35 usa criptografia de envelope por padrão desde 1.28. O scanner exige uma chave própria.
# https://docs.aws.amazon.com/eks/latest/userguide/envelope-encryption.html
#trivy:ignore:AWS-0039:exp:2027-01-30
resource "aws_eks_cluster" "lab" {
  name     = local.prefix
  version  = "1.35"
  role_arn = var.cluster_role
  # O EKS >=1.28 protege os dados de API com chave AWS por padrão.
  dynamic "encryption_config" {
    for_each = var.kms_arn == null ? [] : [var.kms_arn]
    content {
      resources = ["secrets"]
      provider { key_arn = encryption_config.value }
    }
  }
  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }
  vpc_config {
    subnet_ids              = slice(aws_subnet.lab[*].id, 2, 4)
    endpoint_private_access = true
    endpoint_public_access  = var.external_runner
    public_access_cidrs     = var.external_runner ? ["${var.admin_ip}/32"] : null
  }
}
# default_tags não alcança as instâncias e os volumes criados pelo grupo de nós.
resource "aws_launch_template" "nodes" {
  name_prefix = local.prefix
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  dynamic "tag_specifications" {
    for_each = ["instance", "volume"]
    content {
      resource_type = tag_specifications.value
      tags          = local.tags
    }
  }
}
resource "aws_eks_node_group" "lab" {
  cluster_name    = aws_eks_cluster.lab.name
  node_group_name = "lab"
  node_role_arn   = var.node_role
  subnet_ids      = slice(aws_subnet.lab[*].id, 2, 4)
  instance_types  = ["t3.medium"]
  launch_template {
    id      = aws_launch_template.nodes.id
    version = aws_launch_template.nodes.latest_version
  }
  scaling_config {
    desired_size = 2
    max_size     = 2
    min_size     = 1
  }
  depends_on = [aws_route_table_association.private, aws_route_table_association.public]
}
resource "aws_security_group" "db" {
  vpc_id      = aws_vpc.lab.id
  description = "Postgres from isolated worker subnets"
  ingress {
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = slice(aws_subnet.lab[*].cidr_block, 2, 4)
    description = "EKS lab only"
  }
}
variable "db_password" {
  type      = string
  sensitive = true
}
resource "aws_db_instance" "lab" {
  identifier               = local.prefix
  engine                   = "postgres"
  instance_class           = "db.t3.micro"
  allocated_storage        = 20
  storage_type             = "gp2"
  storage_encrypted        = true
  username                 = "solidaryadmin"
  password                 = var.db_password
  db_subnet_group_name     = aws_db_subnet_group.lab.name
  vpc_security_group_ids   = [aws_security_group.db.id]
  backup_retention_period  = 0
  publicly_accessible      = false
  skip_final_snapshot      = true
  delete_automated_backups = true
  monitoring_interval      = 0
  multi_az                 = false
}
output "host" { value = aws_db_instance.lab.address }
output "cluster" { value = aws_eks_cluster.lab.name }
output "images" { value = { for k, v in aws_ecr_repository.images : k => v.repository_url } }
variable "external_runner" {
  description = "Permitir a VPS do ensaio somente pelo endereço IPv4 /32"
  type        = bool
  default     = false
}
variable "kms_arn" {
  type    = string
  default = null
}
