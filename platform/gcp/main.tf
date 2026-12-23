provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

locals {
  # The private API address also has to be announced to your firewall.
  vpn_advertised_cidrs = concat(
    [var.subnet_cidr, var.pods_cidr],
    var.private_cluster_endpoint ? [var.control_plane_cidr] : [],
  )

  services = [
    "artifactregistry.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "iam.googleapis.com",
  ]
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  service            = each.value
  disable_on_destroy = false
}

data "google_project" "this" {
  depends_on = [google_project_service.this]
}

module "network" {
  source = "../../modules/gcp-network"

  name           = var.name
  region         = var.region
  subnet_cidr    = var.subnet_cidr
  pods_cidr      = var.pods_cidr
  services_cidr  = var.services_cidr
  reserved_cidrs = [var.control_plane_cidr]
  onprem_cidrs   = var.onprem_cidrs

  depends_on = [google_project_service.this]
}

module "vpn" {
  source = "../../modules/gcp-vpn"
  count  = var.enable_vpn ? 1 : 0

  name             = var.name
  region           = var.region
  network_id       = module.network.network_id
  peer_ip          = var.vpn_peer_ip
  peer_asn         = var.vpn_peer_asn
  local_asn        = var.vpn_local_asn
  shared_secret    = var.vpn_shared_secret
  advertised_cidrs = local.vpn_advertised_cidrs
}

# On a new project the GKE service agent may not exist yet, so ask for it explicitly.
resource "google_project_service_identity" "gke" {
  provider = google-beta

  project = var.project_id
  service = "container.googleapis.com"

  depends_on = [google_project_service.this]
}

# A dedicated node identity instead of the project's default compute account.
resource "google_service_account" "nodes" {
  account_id   = "${var.name}-nodes"
  display_name = "GKE nodes for ${var.name}"

  depends_on = [google_project_service.this]
}

resource "google_project_iam_member" "nodes" {
  for_each = toset([
    "roles/container.defaultNodeServiceAccount",
    "roles/artifactregistry.reader",
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

# Key rings cannot be deleted in GCP, so a random suffix allows destroy and re-create.
resource "random_id" "keyring" {
  byte_length = 3
}

resource "google_kms_key_ring" "this" {
  name     = "${var.name}-${random_id.keyring.hex}"
  location = var.region

  depends_on = [google_project_service.this]
}

resource "google_kms_crypto_key" "secrets" {
  name            = "gke-secrets"
  key_ring        = google_kms_key_ring.this.id
  rotation_period = "7776000s" # 90 days
}

resource "google_kms_crypto_key_iam_member" "gke" {
  crypto_key_id = google_kms_crypto_key.secrets.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:service-${data.google_project.this.number}@container-engine-robot.iam.gserviceaccount.com"

  depends_on = [google_project_service_identity.gke]
}

resource "google_container_cluster" "this" {
  name                = var.name
  location            = var.region
  enable_autopilot    = true
  deletion_protection = var.deletion_protection

  network    = module.network.network_id
  subnetwork = module.network.subnet_id

  ip_allocation_policy {
    cluster_secondary_range_name  = module.network.pods_range_name
    services_secondary_range_name = module.network.services_range_name
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = var.private_cluster_endpoint
    master_ipv4_cidr_block  = var.control_plane_cidr
  }

  master_authorized_networks_config {
    # Otherwise any Google Cloud public address could also reach the API.
    gcp_public_cidrs_access_enabled = false

    dynamic "cidr_blocks" {
      for_each = var.authorized_cidrs
      content {
        cidr_block = cidr_blocks.value
      }
    }
  }

  cluster_autoscaling {
    auto_provisioning_defaults {
      service_account = google_service_account.nodes.email
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }

  database_encryption {
    state    = "ENCRYPTED"
    key_name = google_kms_crypto_key.secrets.id
  }

  release_channel {
    channel = "REGULAR"
  }

  depends_on = [
    google_kms_crypto_key_iam_member.gke,
    google_project_iam_member.nodes,
  ]
}

resource "google_artifact_registry_repository" "this" {
  repository_id = var.name
  location      = var.region
  format        = "DOCKER"

  depends_on = [google_project_service.this]
}
