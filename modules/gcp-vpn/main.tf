locals {
  # One entry per tunnel, with its BGP link-local /30.
  tunnels = {
    "0" = { interface = 0, router_ip = "169.254.10.1", peer_ip = "169.254.10.2" }
    "1" = { interface = 1, router_ip = "169.254.11.1", peer_ip = "169.254.11.2" }
  }
}

resource "google_compute_ha_vpn_gateway" "this" {
  name    = "${var.name}-vpn"
  region  = var.region
  network = var.network_id
}

resource "google_compute_external_vpn_gateway" "peer" {
  name            = "${var.name}-peer"
  redundancy_type = "SINGLE_IP_INTERNALLY_REDUNDANT"

  interface {
    id         = 0
    ip_address = var.peer_ip
  }
}

resource "google_compute_router" "this" {
  name    = "${var.name}-vpn-router"
  region  = var.region
  network = var.network_id

  bgp {
    asn            = var.local_asn
    advertise_mode = "CUSTOM"

    dynamic "advertised_ip_ranges" {
      for_each = var.advertised_cidrs
      content {
        range = advertised_ip_ranges.value
      }
    }
  }
}

resource "google_compute_vpn_tunnel" "this" {
  for_each = local.tunnels

  name                            = "${var.name}-tunnel-${each.key}"
  region                          = var.region
  vpn_gateway                     = google_compute_ha_vpn_gateway.this.id
  vpn_gateway_interface           = each.value.interface
  peer_external_gateway           = google_compute_external_vpn_gateway.peer.id
  peer_external_gateway_interface = 0
  router                          = google_compute_router.this.id
  shared_secret                   = var.shared_secret
  ike_version                     = 2
}

resource "google_compute_router_interface" "this" {
  for_each = local.tunnels

  name       = "${var.name}-if-${each.key}"
  region     = var.region
  router     = google_compute_router.this.name
  ip_range   = "${each.value.router_ip}/30"
  vpn_tunnel = google_compute_vpn_tunnel.this[each.key].name
}

resource "google_compute_router_peer" "this" {
  for_each = local.tunnels

  name            = "${var.name}-bgp-${each.key}"
  region          = var.region
  router          = google_compute_router.this.name
  interface       = google_compute_router_interface.this[each.key].name
  ip_address      = each.value.router_ip
  peer_ip_address = each.value.peer_ip
  peer_asn        = var.peer_asn
}
