variables {
  cloud_cidrs = ["10.50.0.0/16", "10.51.0.0/20"]
}

run "separate_ranges" {
  command = plan
  variables {
    onprem_cidrs = ["192.168.0.0/16", "10.49.0.0/16"]
  }
  assert {
    condition     = length(output.overlaps) == 0
    error_message = "These ranges do not collide."
  }
}

run "wider_office_range_collides" {
  command = plan
  variables {
    onprem_cidrs = ["10.0.0.0/8"]
  }
  assert {
    condition     = length(output.overlaps) == 2
    error_message = "A range covering the cloud ranges collides with both."
  }
}
