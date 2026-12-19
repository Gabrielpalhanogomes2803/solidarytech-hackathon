variable "db_password" {
  type      = string
  sensitive = true
}
variable "host" { type = string }
variable "revision" { type = string }
variable "enable" {
  type    = bool
  default = false
}
provider "helm" {
  kubernetes { config_path = abspath("${path.module}/lab.kubeconfig") }
}
resource "helm_release" "argo" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "8.3.5"
  timeout          = 600
  values           = [yamlencode({ dex = { enabled = false }, notifications = { enabled = false }, applicationSet = { enabled = false }, configs = { params = { "controller.repo.server.timeout.seconds" = "120" } } })]
}
resource "helm_release" "metrics" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = "3.13.0"
}
resource "helm_release" "bootstrap" {
  name             = "lab-config"
  namespace        = "solidarytech"
  create_namespace = true
  chart            = "${path.module}/config"
  depends_on       = [helm_release.argo]
  set_sensitive {
    name  = "password"
    value = var.db_password
  }
  values = [yamlencode({ host = var.host, registry = "${var.account_id}.dkr.ecr.us-east-1.amazonaws.com/${var.cluster}", revision = var.revision, enabled = var.enable })]
}
