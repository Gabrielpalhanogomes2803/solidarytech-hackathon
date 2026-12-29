variable "cluster_version" { type = string }
variable "admin_ip" {
  description = "IPv4 do executor durante a janela de integração. Nulo mantém a API do EKS somente privada."
  type        = string
  default     = null
  validation {
    condition     = var.admin_ip == null || can(cidrnetmask("${var.admin_ip}/32"))
    error_message = "Informe um IPv4 sem máscara."
  }
}
variable "zones" {
  type = list(string)
  validation {
    condition     = length(distinct(var.zones)) == 2 && length(var.zones) == 2
    error_message = "Informe duas AZs distintas."
  }
}
locals {
  name     = "solidarytech-fiap5"
  services = toset(["ngo", "donation", "volunteer"])
  subnets  = { for i in range(6) : tostring(i) => i }
}
resource "aws_vpc" "main" {
  cidr_block           = "10.42.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = local.name }
}
resource "aws_subnet" "net" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.main.id
  availability_zone = var.zones[each.value % 2]
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 8, each.value)
  tags              = merge({ Name = "${local.name}-${each.key}" }, each.value < 2 ? { "kubernetes.io/role/elb" = "1" } : each.value < 4 ? { "kubernetes.io/role/internal-elb" = "1" } : {})
}
resource "aws_internet_gateway" "gw" { vpc_id = aws_vpc.main.id }
resource "aws_eip" "nat" { domain = "vpc" }
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.net["0"].id
  depends_on    = [aws_internet_gateway.gw]
}
resource "aws_route_table" "rt" {
  count  = 2
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    gateway_id     = count.index == 0 ? aws_internet_gateway.gw.id : null
    nat_gateway_id = count.index == 1 ? aws_nat_gateway.nat.id : null
  }
}
resource "aws_route_table_association" "rt" {
  count          = 4
  subnet_id      = aws_subnet.net[tostring(count.index)].id
  route_table_id = aws_route_table.rt[floor(count.index / 2)].id
}
resource "aws_iam_role" "eks" {
  for_each           = { control = "eks", node = "ec2" }
  name               = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "${each.value}.amazonaws.com" } }] })
}
resource "aws_iam_role_policy_attachment" "eks" {
  for_each   = { AmazonEKSClusterPolicy = "control", AmazonEKSWorkerNodePolicy = "node", AmazonEC2ContainerRegistryPullOnly = "node", AmazonEKS_CNI_Policy = "node" }
  role       = aws_iam_role.eks[each.value].name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}
resource "aws_eks_cluster" "main" {
  name     = local.name
  role_arn = aws_iam_role.eks["control"].arn
  version  = var.cluster_version
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }
  encryption_config {
    resources = ["secrets"]
    provider { key_arn = aws_kms_key.project.arn }
  }
  vpc_config {
    subnet_ids              = [for i in ["2", "3"] : aws_subnet.net[i].id]
    endpoint_private_access = true
    endpoint_public_access  = var.admin_ip != null
    public_access_cidrs     = var.admin_ip == null ? null : ["${var.admin_ip}/32"]
  }
  depends_on = [aws_iam_role_policy_attachment.eks, aws_route_table_association.rt]
}
resource "aws_launch_template" "nodes" {
  name_prefix = local.name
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
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "apps"
  node_role_arn   = aws_iam_role.eks["node"].arn
  subnet_ids      = [for i in ["2", "3"] : aws_subnet.net[i].id]
  instance_types  = ["t3.medium"]
  launch_template {
    id      = aws_launch_template.nodes.id
    version = aws_launch_template.nodes.latest_version
  }
  scaling_config {
    min_size     = 1
    desired_size = 2
    max_size     = 3
  }
}
resource "aws_eks_addon" "identity" {
  cluster_name = aws_eks_cluster.main.name
  addon_name   = "eks-pod-identity-agent"
  depends_on   = [aws_eks_node_group.main]
}
resource "aws_ecr_repository" "app" {
  for_each             = local.services
  name                 = "solidarytech/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration { scan_on_push = true }
}
resource "aws_sqs_queue" "events" {
  name                    = "${local.name}-donations"
  sqs_managed_sse_enabled = true
}
resource "aws_dynamodb_table" "volunteers" {
  name         = "SolidaryTechVolunteers"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "volunteer_id"
  attribute {
    name = "volunteer_id"
    type = "S"
  }
  point_in_time_recovery { enabled = true }
}
resource "aws_db_subnet_group" "db" { subnet_ids = [for i in ["4", "5"] : aws_subnet.net[i].id] }
resource "aws_security_group" "db" {
  name   = local.name
  vpc_id = aws_vpc.main.id
  ingress {
    description     = "Postgres from EKS nodes"
    protocol        = "tcp"
    from_port       = 5432
    to_port         = 5432
    security_groups = [aws_eks_cluster.main.vpc_config[0].cluster_security_group_id]
  }
}
resource "aws_db_instance" "db" {
  identifier                  = local.name
  engine                      = "postgres"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  storage_encrypted           = true
  username                    = "solidaryadmin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.db.name
  vpc_security_group_ids      = [aws_security_group.db.id]
  publicly_accessible         = false
  backup_retention_period     = 7
  skip_final_snapshot         = false
  final_snapshot_identifier   = "${local.name}-${var.snapshot_suffix}"
  copy_tags_to_snapshot       = true
}
variable "snapshot_suffix" { type = string }
output "db_host" { value = aws_db_instance.db.address }
output "queue_url" { value = aws_sqs_queue.events.url }
output "vpc_id" { value = aws_vpc.main.id }
output "repositories" { value = { for k, v in aws_ecr_repository.app : k => v.repository_url } }
resource "aws_kms_key" "project" {
  description             = "SolidaryTech platform"
  enable_key_rotation     = true
  deletion_window_in_days = 10
}
