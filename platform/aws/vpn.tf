# Optional site-to-site VPN to your firewall: two tunnels, with BGP.

resource "aws_vpn_gateway" "this" {
  count = var.enable_vpn ? 1 : 0

  vpc_id          = aws_vpc.this.id
  amazon_side_asn = var.vpn_local_asn
  tags            = { Name = var.name }
}

resource "aws_customer_gateway" "this" {
  count = var.enable_vpn ? 1 : 0

  type       = "ipsec.1"
  ip_address = var.vpn_peer_ip
  bgp_asn    = var.vpn_peer_asn
  tags       = { Name = var.name }
}

resource "aws_vpn_connection" "this" {
  count = var.enable_vpn ? 1 : 0

  type                  = "ipsec.1"
  vpn_gateway_id        = aws_vpn_gateway.this[0].id
  customer_gateway_id   = aws_customer_gateway.this[0].id
  tunnel1_preshared_key = var.vpn_shared_secret
  tunnel2_preshared_key = var.vpn_shared_secret
  tunnel1_ike_versions  = ["ikev2"]
  tunnel2_ike_versions  = ["ikev2"]
  tags                  = { Name = var.name }
}

# Routes your firewall announces reach the nodes and the entry point.
resource "aws_vpn_gateway_route_propagation" "private" {
  count = var.enable_vpn ? 1 : 0

  vpn_gateway_id = aws_vpn_gateway.this[0].id
  route_table_id = aws_route_table.private.id
}
