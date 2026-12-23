mock_provider "google" {}

variables {
  name          = "test"
  region        = "us-central1"
  subnet_cidr   = "10.60.0.0/20"
  pods_cidr     = "10.61.0.0/16"
  services_cidr = "10.62.0.0/20"
}

run "fixed_outbound_and_internal_inbound" {
  command = plan

  assert {
    condition     = google_compute_router_nat.this.nat_ip_allocate_option == "MANUAL_ONLY"
    error_message = "Outbound address must be fixed for allowlisting."
  }
  assert {
    condition     = google_compute_address.ingress.address_type == "INTERNAL"
    error_message = "The ingress address must never be public."
  }
  assert {
    condition     = google_compute_subnetwork.this.private_ip_google_access == true
    error_message = "Private nodes need Google API access."
  }
}

run "separate_office_ranges_are_accepted" {
  command = plan

  variables {
    onprem_cidrs = ["192.168.0.0/16", "10.0.0.0/16"]
  }
}

run "office_range_containing_pods_is_rejected" {
  command = plan

  variables {
    onprem_cidrs = ["10.0.0.0/8"]
  }

  expect_failures = [google_compute_subnetwork.this]
}

run "office_range_inside_services_is_rejected" {
  command = plan

  variables {
    onprem_cidrs = ["10.62.4.0/24"]
  }

  expect_failures = [google_compute_subnetwork.this]
}

run "office_range_over_a_reserved_range_is_rejected" {
  command = plan

  variables {
    reserved_cidrs = ["172.16.0.0/28"]
    onprem_cidrs   = ["172.16.0.0/16"]
  }

  expect_failures = [google_compute_subnetwork.this]
}
