resource "aws_acm_certificate" "lab" {
  private_key      = var.key_pem
  certificate_body = var.cert_pem
}
variable "key_pem" {
  type      = string
  sensitive = true
}
variable "cert_pem" { type = string }
