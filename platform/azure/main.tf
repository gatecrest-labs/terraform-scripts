provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}

locals {
  node_subnet_cidr    = cidrsubnet(var.vnet_cidr, 4, 0)
  gateway_subnet_cidr = cidrsubnet(var.vnet_cidr, 10, 64)
  # Near the top of the node subnet; nodes are given addresses from the bottom.
  ingress_ip = cidrhost(local.node_subnet_cidr, -6)
}

module "cidr_check" {
  source = "../../modules/cidr-overlap"

  cloud_cidrs  = [var.vnet_cidr, var.pod_cidr, var.service_cidr]
  onprem_cidrs = var.onprem_cidrs
}

resource "azurerm_resource_group" "this" {
  name     = var.name
  location = var.location
}

# App disks live apart from the cluster: removing a cluster deletes its own disk group.
resource "azurerm_resource_group" "data" {
  name     = "${var.name}-data"
  location = var.location
}

# ---- Network ----

resource "azurerm_virtual_network" "this" {
  name                = "${var.name}-vnet"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_cidr]

  lifecycle {
    precondition {
      condition     = length(module.cidr_check.overlaps) == 0
      error_message = "Network ranges collide: ${join("; ", module.cidr_check.overlaps)}."
    }
  }
}

resource "azurerm_subnet" "nodes" {
  name                 = "${var.name}-nodes"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [local.node_subnet_cidr]
}

# Outbound internet traffic always leaves from this address.
resource "azurerm_public_ip" "nat" {
  name                = "${var.name}-nat-egress"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_nat_gateway" "this" {
  name                = "${var.name}-nat"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku_name            = "Standard"
}

resource "azurerm_nat_gateway_public_ip_association" "this" {
  nat_gateway_id       = azurerm_nat_gateway.this.id
  public_ip_address_id = azurerm_public_ip.nat.id
}

resource "azurerm_subnet_nat_gateway_association" "nodes" {
  subnet_id      = azurerm_subnet.nodes.id
  nat_gateway_id = azurerm_nat_gateway.this.id
}
