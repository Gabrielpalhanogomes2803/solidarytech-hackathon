resource "aws_secretsmanager_secret" "app" {
  for_each    = toset(["ngo", "donation"])
  name_prefix = "solidarytech-${each.key}-"
}
locals {
  permissions = {
    donation  = [{ Action = ["sqs:SendMessage"], Resource = [aws_sqs_queue.events.arn], Effect = "Allow" }]
    volunteer = [{ Action = ["dynamodb:DescribeTable", "dynamodb:PutItem", "dynamodb:Scan"], Resource = [aws_dynamodb_table.volunteers.arn], Effect = "Allow" }]
    schema    = [{ Action = ["secretsmanager:GetSecretValue"], Resource = [aws_db_instance.db.master_user_secret[0].secret_arn], Effect = "Allow" }, { Action = ["secretsmanager:GetSecretValue", "secretsmanager:PutSecretValue"], Resource = [for s in aws_secretsmanager_secret.app : s.arn], Effect = "Allow" }]
    external  = [{ Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"], Resource = [for s in aws_secretsmanager_secret.app : s.arn], Effect = "Allow" }]
  }
}
resource "aws_iam_role" "pod" {
  for_each           = local.permissions
  name               = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "pods.eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }] })
}
resource "aws_iam_role_policy" "pod" {
  for_each = local.permissions
  role     = aws_iam_role.pod[each.key].id
  policy   = jsonencode({ Version = "2012-10-17", Statement = each.value })
}
resource "aws_eks_pod_identity_association" "app" {
  for_each        = local.permissions
  cluster_name    = aws_eks_cluster.main.name
  namespace       = each.key == "external" ? "external-secrets" : "solidarytech"
  service_account = each.key
  role_arn        = aws_iam_role.pod[each.key].arn
  depends_on      = [aws_eks_addon.identity]
}
variable "github_oidc_arn" {
  type    = string
  default = null
}
# Repositórios novos emitem o subject imutável, com os IDs do dono e do repositório.
# Conferir: gh api repos/DONO/REPO/actions/oidc/customization/sub --jq .sub_claim_prefix
variable "github_subject_prefix" {
  type    = string
  default = "repo:Gabrielpalhanogomes2803@244806121/solidarytech-hackathon@1503376459"
}
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.github_oidc_arn == null ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
resource "aws_iam_role" "publisher" {
  name               = "${local.name}-publisher"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Federated = coalesce(var.github_oidc_arn, try(aws_iam_openid_connect_provider.github[0].arn, null)) }, Action = "sts:AssumeRoleWithWebIdentity", Condition = { StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com", "token.actions.githubusercontent.com:sub" = "${var.github_subject_prefix}:ref:refs/heads/main" } } }] })
}
resource "aws_iam_role_policy" "publish" {
  role   = aws_iam_role.publisher.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" }, { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:CompleteLayerUpload", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart", "ecr:DescribeImages", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"], Resource = [for r in aws_ecr_repository.app : r.arn] }] })
}
output "publisher" { value = aws_iam_role.publisher.arn }
output "secret_ids" { value = merge({ master = aws_db_instance.db.master_user_secret[0].secret_arn }, { for k, v in aws_secretsmanager_secret.app : k => v.name }) }
