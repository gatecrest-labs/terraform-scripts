mock_provider "google" {
  mock_data "google_container_cluster" {
    defaults = {
      endpoint    = "192.0.2.1"
      master_auth = [{ cluster_ca_certificate = "ZXhhbXBsZQ==" }]
    }
  }
}
mock_provider "kubernetes" {}

variables {
  project_id = "example-project"
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/f5health:1a2b3c4"
  hostname   = "f5health.example.internal"
}
run "real_mode_uses_your_device_list" {
  command = plan
  variables {
    devices_file = "tests/devices.json"
  }
  assert {
    condition     = local.app_spec.env["DEVICES_FILE"] == "/app/config/devices.json" && strcontains(local.app_spec.config_files["/app/config/devices.json"], "bigip-a")
    error_message = "The device list is mounted read-only."
  }
  assert {
    condition     = toset(local.app_spec.secret_keys) == toset(["SECRET_KEY", "BIGIP_USERNAME", "BIGIP_PASSWORD"])
    error_message = "Required secrets."
  }
  assert {
    condition     = local.app_spec.env["USERS_FILE"] == "/app/data/users.json" && local.app_spec.env["TRUST_PROXY_HOPS"] == "1" && local.app_spec.env["COOKIE_SECURE"] == "true" && !contains(local.app_spec.command, "--certfile")
    error_message = "Users are on the disk, and HTTPS ends at the entry point."
  }
}

run "demo_mode_needs_no_devices_but_still_a_session_key" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition     = local.app_spec.env["DEMO_MODE"] == "true" && toset(local.app_spec.secret_keys) == toset(["SECRET_KEY"]) && length(local.app_spec.config_files) == 0
    error_message = "Demo serves the built-in devices."
  }
}

run "real_mode_needs_a_device_list" {
  command         = plan
  expect_failures = [var.devices_file]
}
