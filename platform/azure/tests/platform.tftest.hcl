mock_provider "azurerm" {
  mock_resource "azurerm_virtual_network" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/virtualNetworks/v"
    }
  }
  mock_resource "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/virtualNetworks/v/subnets/s"
    }
  }
  mock_resource "azurerm_public_ip" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/publicIPAddresses/p"
    }
  }
  mock_resource "azurerm_nat_gateway" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/natGateways/n"
    }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/s/resourceGroups/r/providers/Microsoft.ManagedIdentity/userAssignedIdentities/i"
      principal_id = "11111111-1111-1111-1111-111111111111"
      client_id    = "22222222-2222-2222-2222-222222222222"
    }
  }
  mock_resource "azurerm_resource_group" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r"
    }
  }
  mock_resource "azurerm_container_registry" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.ContainerRegistry/registries/a"
    }
  }
  mock_resource "azurerm_virtual_network_gateway" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/virtualNetworkGateways/g"
    }
  }
  mock_resource "azurerm_local_network_gateway" {
    defaults = {
      id = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/localNetworkGateways/l"
    }
  }
}
mock_provider "random" {}

variables {
  subscription_id  = "11111111-1111-1111-1111-111111111111"
  authorized_cidrs = ["203.0.113.0/24"]
}

run "cluster_defaults" {
  command = plan

  override_resource {
    target          = azurerm_public_ip.nat
    override_during = plan
    values = {
      id         = "/subscriptions/s/resourceGroups/r/providers/Microsoft.Network/publicIPAddresses/p"
      ip_address = "203.0.113.50"
    }
  }

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.api_server_access_profile[0].authorized_ip_ranges) == toset(["203.0.113.0/24", "203.0.113.50/32"])
    error_message = "Only the listed ranges and the cluster's own address may reach the API."
  }
  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_policy == "cilium"
    error_message = "Network policies must be enforced."
  }
  assert {
    condition     = azurerm_container_registry.this.admin_enabled == false
    error_message = "The registry must not have a shared password."
  }
  assert {
    condition     = length(azurerm_virtual_network_gateway.this) == 0
    error_message = "VPN is off by default."
  }
  assert {
    condition     = output.ingress_ip == "10.70.15.250" && output.source_cidr == "10.70.0.0/20"
    error_message = "Documented addresses have changed."
  }
}

run "vpn_when_enabled" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_peer_bgp_ip   = "192.168.255.1"
    vpn_shared_secret = "example-shared-secret-value"
    onprem_cidrs      = ["192.168.0.0/16"]
  }

  assert {
    condition     = length(azurerm_virtual_network_gateway_connection.this) == 1
    error_message = "VPN should be created."
  }
}

run "vpn_without_peer_details_is_rejected" {
  command = plan

  variables {
    enable_vpn   = true
    onprem_cidrs = ["192.168.0.0/16"]
  }

  expect_failures = [var.vpn_peer_ip, var.vpn_peer_asn, var.vpn_peer_bgp_ip, var.vpn_shared_secret]
}

run "colliding_networks_are_rejected" {
  command = plan

  variables {
    onprem_cidrs = ["10.0.0.0/8"]
  }

  expect_failures = [azurerm_virtual_network.this]
}

run "open_api_access_is_rejected" {
  command = plan

  variables {
    authorized_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.authorized_cidrs]
}

run "private_endpoint_has_no_public_ranges" {
  command = plan

  variables {
    private_cluster_endpoint = true
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled && length(azurerm_kubernetes_cluster.this.api_server_access_profile) == 0
    error_message = "A private cluster has no public API."
  }
}

run "example_subscription_is_rejected" {
  command = plan

  variables {
    subscription_id = "00000000-0000-0000-0000-000000000000"
  }

  expect_failures = [var.subscription_id]
}

run "link_local_bgp_address_is_rejected" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_peer_bgp_ip   = "169.254.21.2"
    vpn_shared_secret = "example-shared-secret-value"
    onprem_cidrs      = ["192.168.0.0/16"]
  }

  expect_failures = [var.vpn_peer_bgp_ip]
}
