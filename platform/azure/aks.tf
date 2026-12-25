resource "azurerm_user_assigned_identity" "cluster" {
  name                = "${var.name}-cluster"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
}

# Lets the cluster place its load balancer in the network and create disks in the data group.
resource "azurerm_role_assignment" "network" {
  scope                = azurerm_virtual_network.this.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_role_assignment" "data" {
  scope                = azurerm_resource_group.data.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

# What the nodes use to pull images.
resource "azurerm_user_assigned_identity" "nodes" {
  name                = "${var.name}-nodes"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
}

# AKS requires this before the cluster identity may give the nodes theirs.
resource "azurerm_role_assignment" "nodes_identity" {
  scope                = azurerm_user_assigned_identity.nodes.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

# The API is public only to the ranges you list, and can be made private.
# trivy:ignore:AZU-0041
resource "azurerm_kubernetes_cluster" "this" {
  name                = var.name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = var.name
  kubernetes_version  = var.kubernetes_version
  sku_tier            = "Free"

  role_based_access_control_enabled = true

  private_cluster_enabled   = var.private_cluster_endpoint
  automatic_upgrade_channel = "patch"

  # Only the node pool below; AKS does not add nodes of its own choosing.
  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name           = "default"
    vm_size        = var.node_vm_size
    node_count     = var.node_count
    vnet_subnet_id = azurerm_subnet.nodes.id
    zones          = var.zones

    # Lets Terraform change the node size without rebuilding the cluster.
    temporary_name_for_rotation = "rotating"

    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.nodes.client_id
    object_id                 = azurerm_user_assigned_identity.nodes.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.nodes.id
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    # Cilium enforces the network policies.
    network_data_plane = "cilium"
    network_policy     = "cilium"
    pod_cidr           = var.pod_cidr
    service_cidr       = var.service_cidr
    dns_service_ip     = cidrhost(var.service_cidr, 10)
    load_balancer_sku  = "standard"
    outbound_type      = "userAssignedNATGateway"
  }

  dynamic "api_server_access_profile" {
    for_each = var.private_cluster_endpoint ? [] : [1]
    content {
      # The nodes reach the API from the NAT address.
      authorized_ip_ranges = concat(var.authorized_cidrs, ["${azurerm_public_ip.nat.ip_address}/32"])
    }
  }

  depends_on = [
    azurerm_role_assignment.network,
    azurerm_role_assignment.data,
    azurerm_role_assignment.nodes_identity,
    azurerm_nat_gateway_public_ip_association.this,
    azurerm_subnet_nat_gateway_association.nodes,
  ]
}

# Registry names are unique across all of Azure.
resource "random_id" "registry" {
  byte_length = 4
}

resource "azurerm_container_registry" "this" {
  name                = "${replace(var.name, "-", "")}${random_id.registry.hex}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = "Basic"
  admin_enabled       = false
}

resource "azurerm_role_assignment" "pull" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.nodes.principal_id
}
