mock_provider "aws" {
  mock_data "aws_eks_cluster" {
    defaults = {
      endpoint              = "https://192.0.2.1"
      certificate_authority = [{ data = "ZXhhbXBsZQ==" }]
      vpc_config            = [{ vpc_id = "vpc-0123", cluster_security_group_id = "sg-0123" }]
    }
  }
  mock_data "aws_eks_node_group" {
    defaults = {
      resources = [{ autoscaling_groups = [{ name = "example-asg" }], remote_access_security_group_id = "" }]
    }
  }
  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/net/x/1" }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/x/1" }
  }
}
mock_provider "helm" {}
mock_provider "kubernetes" {}

variables {
  ingress_ip   = "10.50.65.10"
  client_cidrs = ["192.168.0.0/16"]
}

run "entry_point_is_internal_only" {
  command = plan

  assert {
    condition     = aws_lb.ingress.internal == true
    error_message = "The load balancer must be internal."
  }
  assert {
    condition     = one(aws_lb.ingress.subnet_mapping).private_ipv4_address == "10.50.65.10"
    error_message = "The load balancer must use the reserved address."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).service.spec.externalTrafficPolicy == "Local" && aws_lb_target_group.ingress["websecure"].preserve_client_ip == "true"
    error_message = "Apps need the user's real address for lockouts and audit logs."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).ports.websecure.nodePort == aws_lb_target_group.ingress["websecure"].port
    error_message = "The load balancer must forward to the port Traefik listens on."
  }
  assert {
    condition     = yamldecode(helm_release.traefik.values[0]).ports.web.http.redirections.entryPoint.to == "websecure"
    error_message = "HTTP must redirect to HTTPS."
  }
  assert {
    condition     = toset([for r in aws_vpc_security_group_ingress_rule.nlb : r.cidr_ipv4]) == toset(["192.168.0.0/16"])
    error_message = "Only your networks may reach the entry point."
  }
  assert {
    condition     = kubernetes_storage_class_v1.retain.reclaim_policy == "Retain"
    error_message = "Disks must survive an app being destroyed."
  }
}

run "public_looking_address_is_rejected" {
  command = plan

  variables {
    ingress_ip = "203.0.113.5"
  }

  expect_failures = [var.ingress_ip]
}

run "open_access_is_rejected" {
  command = plan

  variables {
    client_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.client_cidrs]
}
