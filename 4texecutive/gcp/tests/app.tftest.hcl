mock_provider "google" {
  mock_data "google_container_cluster" {
    defaults = {
      endpoint    = "192.0.2.1"
      master_auth = [{ cluster_ca_certificate = "ZXhhbXBsZQ==" }]
    }
  }
}
mock_provider "kubernetes" {
  mock_data "kubernetes_service_v1" {
    defaults = {
      spec = [{ cluster_ip = "10.0.0.10" }]
    }
  }
}

variables {
  project_id = "example-project"
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/4texecutive:1a2b3c4"
  hostname   = "4texecutive.example.internal"
}
run "the_disk_holds_everything_the_app_writes" {
  command = plan
  assert {
    condition     = local.app_spec.data_mount_path == "/app/config" && local.app_spec.linked_files == ["/app/metrics.db"] && local.app_spec.linked_dirs == ["/app/generated"]
    error_message = "Settings, the metrics database and generated reports must survive a restart."
  }
  assert {
    condition     = toset(local.app_spec.secret_keys) == toset(["SECRET_KEY"]) && local.app_spec.env["COOKIE_SECURE"] == "true" && !contains(local.app_spec.command, "--certfile")
    error_message = "HTTPS ends at the entry point."
  }
}

run "starter_files_put_admin_in_the_administrators_group" {
  command = plan
  assert {
    condition     = jsondecode(local.app_spec.config_files["/app/config/examples/users.example.json"]) == { users = [] } && contains(jsondecode(local.app_spec.config_files["/app/config/examples/groups.example.json"]).administrators.members, "admin")
    error_message = "The disk hides the image's examples, so they are supplied."
  }
}

run "other_apps_are_reached_through_the_entry_point_with_your_certificate" {
  command = plan
  variables {
    app_hostnames       = ["chkhealth.example.internal"]
    ca_certificate_file = "tests/app.tftest.hcl"
  }
  assert {
    condition     = jsonencode(module.app.host_aliases) == jsonencode({ "10.0.0.10" = ["chkhealth.example.internal"] }) && local.app_spec.env["REQUESTS_CA_BUNDLE"] == "/app/ca.pem" && contains(keys(local.app_spec.config_files), "/app/ca.pem")
    error_message = "Verification stays on, with your certificate trusted."
  }
}
