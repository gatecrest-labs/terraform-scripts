output "subscription_id" {
  value       = var.subscription_id
  description = "Azure subscription."
}

output "resource_group_name" {
  value       = azurerm_resource_group.this.name
  description = "Resource group of the cluster."
}

output "disk_resource_group_name" {
  value       = azurerm_resource_group.data.name
  description = "Resource group app disks are created in."
}

output "cluster_name" {
  value       = azurerm_kubernetes_cluster.this.name
  description = "AKS cluster name."
}

output "kubeconfig_command" {
  value       = "az aks get-credentials --resource-group ${azurerm_resource_group.this.name} --name ${azurerm_kubernetes_cluster.this.name} --subscription ${var.subscription_id} --overwrite-existing"
  description = "Run this to point kubectl at the cluster."
}

output "registry_url" {
  value       = azurerm_container_registry.this.login_server
  description = "Where to push app images."
}

output "nat_egress_ip" {
  value       = azurerm_public_ip.nat.ip_address
  description = "Source address seen by internet destinations."
}

output "source_cidr" {
  value       = local.node_subnet_cidr
  description = "Source range seen by your systems over VPN. Allow this on FortiManager, Check Point and BIG-IP."
}

output "ingress_ip" {
  value       = local.ingress_ip
  description = "Internal address to point app DNS records at, once platform/azure/ingress is applied."
}

output "vpn_gateway_ip" {
  value       = var.enable_vpn ? azurerm_public_ip.vpn[0].ip_address : null
  description = "Azure VPN address to configure on your firewall."
}

output "vpn_bgp_address" {
  value       = try(azurerm_virtual_network_gateway.this[0].bgp_settings[0].peering_addresses[0].default_addresses[0], null)
  description = "Azure's BGP address, inside the tunnel."
}
