mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/example" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:123456789012:key/example" }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 1 }
  }
}

variables {
  authorized_cidrs = ["203.0.113.0/24"]
}

run "private_encrypted_cluster" {
  command = plan

  assert {
    condition     = aws_eks_cluster.this.vpc_config[0].endpoint_private_access && toset(aws_eks_cluster.this.vpc_config[0].public_access_cidrs) == toset(["203.0.113.0/24"])
    error_message = "Only the listed ranges may reach the API."
  }
  assert {
    condition     = contains(aws_eks_cluster.this.encryption_config[0].resources, "secrets")
    error_message = "Secrets must be encrypted with the KMS key."
  }
  assert {
    condition     = aws_launch_template.nodes.metadata_options[0].http_put_response_hop_limit == 1
    error_message = "Pods must not reach the node's credentials."
  }
  assert {
    condition     = jsondecode(aws_eks_addon.network["vpc-cni"].configuration_values).enableNetworkPolicy == "true"
    error_message = "Network policies must be enforced."
  }
  assert {
    condition     = length(aws_vpn_connection.this) == 0
    error_message = "VPN is off by default."
  }
  assert {
    condition     = contains(keys(aws_ecr_repository.app), "chkhealth") && length(aws_ecr_repository.app) == 7
    error_message = "Every app in scripts/apps.env needs an image repository."
  }
  assert {
    condition     = output.ingress_ip == "10.50.65.10" && output.source_cidr == "10.50.0.0/19"
    error_message = "Documented addresses have changed."
  }
}

run "vpn_when_enabled" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_shared_secret = "example_shared_secret_value"
    onprem_cidrs      = ["192.168.0.0/16"]
  }

  assert {
    condition     = length(aws_vpn_connection.this) == 1 && length(aws_vpn_gateway_route_propagation.private) == 1
    error_message = "VPN and its routes should be created."
  }
}

run "vpn_without_peer_details_is_rejected" {
  command = plan

  variables {
    enable_vpn   = true
    onprem_cidrs = ["192.168.0.0/16"]
  }

  expect_failures = [var.vpn_peer_ip, var.vpn_peer_asn, var.vpn_shared_secret]
}

run "key_aws_would_refuse_is_rejected" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_shared_secret = "abc+def/ghi=jklmnopqrstu"
    onprem_cidrs      = ["192.168.0.0/16"]
  }

  expect_failures = [var.vpn_shared_secret]
}

run "colliding_networks_are_rejected" {
  command = plan

  variables {
    onprem_cidrs = ["10.0.0.0/8"]
  }

  expect_failures = [aws_vpc.this]
}

run "open_api_access_is_rejected" {
  command = plan

  variables {
    authorized_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.authorized_cidrs]
}

run "private_endpoint_is_reachable_over_vpn" {
  command = plan

  variables {
    private_cluster_endpoint = true
    authorized_cidrs         = ["192.168.0.0/16"]
  }

  assert {
    condition     = aws_eks_cluster.this.vpc_config[0].endpoint_public_access == false && length(aws_vpc_security_group_ingress_rule.private_api) == 1
    error_message = "A private API must let your network in."
  }
}
