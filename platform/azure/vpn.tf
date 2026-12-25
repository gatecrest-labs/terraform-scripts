# Optional site-to-site VPN to your firewall, with BGP.

resource "azurerm_subnet" "gateway" {
  count = var.enable_vpn ? 1 : 0

  # Azure requires this exact name.
  name                 = "GatewaySubnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [local.gateway_subnet_cidr]
}

resource "azurerm_public_ip" "vpn" {
  count = var.enable_vpn ? 1 : 0

  name                = "${var.name}-vpn"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
}

resource "azurerm_virtual_network_gateway" "this" {
  count = var.enable_vpn ? 1 : 0

  name                = "${var.name}-vpn"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  type                = "Vpn"
  vpn_type            = "RouteBased"
  sku                 = var.vpn_sku
  bgp_enabled         = true

  ip_configuration {
    name                          = "default"
    public_ip_address_id          = azurerm_public_ip.vpn[0].id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.gateway[0].id
  }

  bgp_settings {
    asn = var.vpn_local_asn
  }
}

resource "azurerm_local_network_gateway" "this" {
  count = var.enable_vpn ? 1 : 0

  name                = "${var.name}-firewall"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  gateway_address     = var.vpn_peer_ip

  bgp_settings {
    asn                 = var.vpn_peer_asn
    bgp_peering_address = var.vpn_peer_bgp_ip
  }
}

resource "azurerm_virtual_network_gateway_connection" "this" {
  count = var.enable_vpn ? 1 : 0

  name                       = "${var.name}-vpn"
  location                   = azurerm_resource_group.this.location
  resource_group_name        = azurerm_resource_group.this.name
  type                       = "IPsec"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.this[0].id
  local_network_gateway_id   = azurerm_local_network_gateway.this[0].id
  shared_key                 = var.vpn_shared_secret
  connection_protocol        = "IKEv2"
  bgp_enabled                = true
}
