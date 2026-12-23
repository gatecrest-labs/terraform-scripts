mock_provider "google" {}

variables {
  name             = "test"
  region           = "us-central1"
  network_id       = "projects/p/global/networks/n"
  peer_ip          = "203.0.113.10"
  peer_asn         = 65010
  local_asn        = 64514
  shared_secret    = "example-shared-secret-value"
  advertised_cidrs = ["10.60.0.0/20", "10.61.0.0/16"]
}

run "two_tunnels_with_bgp" {
  command = plan

  assert {
    condition     = length(google_compute_vpn_tunnel.this) == 2
    error_message = "HA VPN needs two tunnels."
  }
  assert {
    condition     = length(google_compute_router_peer.this) == 2
    error_message = "Each tunnel needs a BGP session."
  }
  assert {
    condition     = google_compute_external_vpn_gateway.peer.redundancy_type == "SINGLE_IP_INTERNALLY_REDUNDANT"
    error_message = "The peer is one firewall address."
  }
  assert {
    condition     = toset([for r in google_compute_router.this.bgp[0].advertised_ip_ranges : r.range]) == toset(["10.60.0.0/20", "10.61.0.0/16"])
    error_message = "Pod addresses must be advertised, or replies cannot get back."
  }
}

run "bad_peer_ip_is_rejected" {
  command = plan
  variables {
    peer_ip = ""
  }
  expect_failures = [var.peer_ip]
}

run "short_secret_is_rejected" {
  command = plan
  variables {
    shared_secret = "short"
  }
  expect_failures = [var.shared_secret]
}

run "same_asn_is_rejected" {
  command = plan
  variables {
    peer_asn = 64514
  }
  expect_failures = [var.peer_asn]
}
