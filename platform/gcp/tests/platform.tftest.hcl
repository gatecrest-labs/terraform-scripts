mock_provider "google" {}
mock_provider "google-beta" {}
mock_provider "random" {}

variables {
  project_id       = "example-project"
  authorized_cidrs = ["203.0.113.0/24"]
}

run "private_encrypted_cluster" {
  command = plan

  assert {
    condition     = google_container_cluster.this.private_cluster_config[0].enable_private_nodes == true
    error_message = "Nodes must be private."
  }
  assert {
    condition     = google_container_cluster.this.database_encryption[0].state == "ENCRYPTED"
    error_message = "Secrets must be encrypted with the KMS key."
  }
  assert {
    condition     = google_container_cluster.this.enable_autopilot == true
    error_message = "Autopilot is expected."
  }
  assert {
    condition     = google_container_cluster.this.master_authorized_networks_config[0].gcp_public_cidrs_access_enabled == false
    error_message = "Only the listed ranges may reach the API."
  }
  assert {
    condition     = google_project_service_identity.gke.service == "container.googleapis.com"
    error_message = "The GKE service agent must exist before it is granted the key."
  }
  assert {
    condition     = length(module.vpn) == 0
    error_message = "VPN is off by default."
  }
}

run "vpn_when_enabled" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_shared_secret = "example-shared-secret-value"
    onprem_cidrs      = ["192.168.0.0/16"]
  }

  assert {
    condition     = length(module.vpn) == 1
    error_message = "VPN should be created."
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

run "empty_api_access_list_is_rejected" {
  command = plan

  variables {
    authorized_cidrs = []
  }

  expect_failures = [var.authorized_cidrs]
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
  }

  assert {
    condition     = contains(local.vpn_advertised_cidrs, "172.16.0.0/28")
    error_message = "Your firewall needs a route to the private Kubernetes API."
  }
}

run "vpn_without_office_ranges_is_rejected" {
  command = plan

  variables {
    enable_vpn        = true
    vpn_peer_ip       = "203.0.113.10"
    vpn_peer_asn      = 65010
    vpn_shared_secret = "example-shared-secret-value"
  }

  expect_failures = [var.onprem_cidrs]
}

run "example_project_is_rejected" {
  command = plan

  variables {
    project_id = "your-gcp-project-id"
  }

  expect_failures = [var.project_id]
}
