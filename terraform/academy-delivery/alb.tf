variable "cluster" { type = string }
variable "vpc" { type = string }
variable "subnets" { type = list(string) }
variable "admin_ip" { type = string }
variable "asg" { type = string }
variable "eks_sg" { type = string }
locals { ports = { ngo = 30081, donation = 30082, volunteer = 30083 } }
resource "aws_security_group" "alb" {
  name        = var.cluster
  description = "Synthetic tests from runner only"
  vpc_id      = var.vpc
  ingress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["${var.admin_ip}/32"]
    description = "VPS only"
  }
  egress {
    protocol        = "tcp"
    from_port       = 30081
    to_port         = 30083
    security_groups = [var.eks_sg]
    description     = "Lab NodePorts"
  }
}
resource "aws_vpc_security_group_ingress_rule" "nodes" {
  security_group_id            = var.eks_sg
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 30081
  to_port                      = 30083
  description                  = "Lab ALB"
}
resource "aws_lb" "lab" {
  name                       = var.cluster
  internal                   = !var.external_runner
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.subnets
  drop_invalid_header_fields = true
}
resource "aws_lb_target_group" "app" {
  for_each             = local.ports
  name                 = "${var.cluster}-${each.key}"
  port                 = each.value
  protocol             = "HTTP"
  vpc_id               = var.vpc
  deregistration_delay = 10
  health_check {
    path              = "/ready"
    interval          = 15
    healthy_threshold = 2
  }
}
resource "aws_autoscaling_attachment" "lab" {
  for_each               = local.ports
  autoscaling_group_name = var.asg
  lb_target_group_arn    = aws_lb_target_group.app[each.key].arn
}
resource "aws_lb_listener" "lab" {
  load_balancer_arn = aws_lb.lab.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.lab.arn
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      status_code  = "404"
    }
  }
}
resource "aws_lb_listener_rule" "app" {
  for_each     = local.ports
  listener_arn = aws_lb_listener.lab.arn
  priority     = each.value
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[each.key].arn
  }
  condition {
    path_pattern { values = ["/${each.key}s", "/${each.key}s/*"] }
  }
}
output "address" { value = aws_lb.lab.dns_name }
variable "external_runner" {
  description = "Permitir a VPS do ensaio somente pelo endereço IPv4 /32"
  type        = bool
  default     = false
}
