output "gateway_ips" {
  description = "Cloud-side public addresses to configure on your firewall, by tunnel."
  value       = { for i in google_compute_ha_vpn_gateway.this.vpn_interfaces : tostring(i.id) => i.ip_address }
}

output "bgp_addresses" {
  description = "BGP addresses per tunnel: cloud side and your firewall side."
  value       = { for k, t in local.tunnels : k => { cloud = t.router_ip, firewall = t.peer_ip, netmask = "255.255.255.252" } }
}
