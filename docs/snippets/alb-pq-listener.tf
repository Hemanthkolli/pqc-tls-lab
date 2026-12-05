# UNTESTED SNIPPET - never initialised, planned or applied in this lab.
# Only `terraform fmt -check` was run on it. Review, adapt and run it through
# your own pipeline (plan + review) before using it anywhere.
#
# Adds an HTTPS listener with a post-quantum hybrid security policy to an
# existing Application Load Balancer.

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # pin to the version your team uses
    }
  }
}

variable "alb_arn" {
  type        = string
  description = "ARN of the existing Application Load Balancer."
}

variable "certificate_arn" {
  type        = string
  description = "ACM certificate ARN (a normal RSA/ECDSA certificate; PQ key exchange needs no new certificate)."
}

variable "target_group_arn" {
  type        = string
  description = "Target group that receives the traffic."
}

variable "tags" {
  type        = map(string)
  description = "Tags for every resource."
  default     = {}
}

resource "aws_lb_listener" "https_pq" {
  load_balancer_arn = var.alb_arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = var.certificate_arn

  # TLS 1.3 + TLS 1.2, hybrid ML-KEM groups (X25519MLKEM768, SecP256r1MLKEM768,
  # SecP384r1MLKEM1024) offered alongside classic ECDHE. Classic clients still work.
  # Stricter: ELBSecurityPolicy-TLS13-1-3-PQ-2025-09 (TLS 1.3 only).
  # FIPS: ELBSecurityPolicy-TLS13-1-2-Res-FIPS-PQ-2025-09.
  ssl_policy = "ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09"

  default_action {
    type             = "forward"
    target_group_arn = var.target_group_arn
  }

  tags = var.tags
}
