locals {
  ours = concat([var.subnet_cidr, var.pods_cidr, var.services_cidr], var.reserved_cidrs)

  # Each range as a [first, last+1] pair of integers, so overlaps can be compared.
  ranges = {
    for cidr in distinct(concat(local.ours, var.onprem_cidrs)) :
    cidr => {
      start = sum([for i, octet in split(".", cidrhost(cidr, 0)) : tonumber(octet) * pow(256, 3 - i)])
      size  = pow(2, 32 - tonumber(split("/", cidr)[1]))
    }
  }

  overlaps = flatten([
    for office in var.onprem_cidrs : [
      for ours in local.ours : "${office} overlaps ${ours}"
      if local.ranges[office].start < local.ranges[ours].start + local.ranges[ours].size
      && local.ranges[ours].start < local.ranges[office].start + local.ranges[office].size
    ]
  ])
}

resource "google_compute_network" "this" {
  name                    = "${var.name}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "this" {
  name                     = "${var.name}-subnet"
  region                   = var.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  log_config {
    aggregation_interval = "INTERVAL_10_MIN"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }

  lifecycle {
    precondition {
      condition     = length(local.overlaps) == 0
      error_message = "Network ranges collide: ${join("; ", local.overlaps)}."
    }
  }
}

resource "google_compute_router" "this" {
  name    = "${var.name}-nat-router"
  region  = var.region
  network = google_compute_network.this.id
}

# Outbound internet traffic always leaves from this address.
resource "google_compute_address" "nat" {
  name   = "${var.name}-nat-egress"
  region = var.region
}

resource "google_compute_router_nat" "this" {
  name                               = "${var.name}-nat"
  router                             = google_compute_router.this.name
  region                             = var.region
  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.nat.self_link]
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

resource "google_compute_address" "ingress" {
  name         = "${var.name}-ingress"
  region       = var.region
  subnetwork   = google_compute_subnetwork.this.id
  address_type = "INTERNAL"
}
