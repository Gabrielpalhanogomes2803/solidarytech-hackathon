variable "vpc_id" { type = string }
variable "enable_sync" { default = false }
data "aws_eks_cluster" "main" { name = "solidarytech-fiap5" }
provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.main.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.main.certificate_authority[0].data)
    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.main.name, "--region", var.region]
    }
  }
}
resource "aws_iam_role" "alb" {
  name               = "solidarytech-fiap5-alb"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "pods.eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }] })
}
resource "aws_iam_role_policy" "alb" {
  role   = aws_iam_role.alb.id
  policy = file("${path.module}/alb.json")
}
resource "aws_eks_pod_identity_association" "alb" {
  cluster_name    = data.aws_eks_cluster.main.name
  namespace       = "kube-system"
  service_account = "alb"
  role_arn        = aws_iam_role.alb.arn
}
resource "helm_release" "alb" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "1.13.3"
  values     = [yamlencode({ clusterName = data.aws_eks_cluster.main.name, region = var.region, vpcId = var.vpc_id, serviceAccount = { name = "alb" }, defaultTags = local.tags })]
  depends_on = [aws_eks_pod_identity_association.alb, aws_iam_role_policy.alb]
}
resource "helm_release" "metrics" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = "3.13.0"
}
resource "helm_release" "secrets" {
  name             = "external-secrets"
  namespace        = "external-secrets"
  create_namespace = true
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = "0.19.2"
  values           = [yamlencode({ serviceAccount = { name = "external" }, installCRDs = true })]
}
resource "helm_release" "argo" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "8.3.5"
  timeout          = 900
  values           = [yamlencode({ extraObjects = var.enable_sync ? [yamldecode(file("${path.module}/../../gitops/cluster/application.yaml"))] : [] })]
  depends_on       = [helm_release.secrets, helm_release.alb, helm_release.metrics]
}
