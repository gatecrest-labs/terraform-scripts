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
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/4tanalyst:1a2b3c4"
  hostname   = "4tanalyst.example.internal"
}
run "http_server_with_its_own_host_name_allowed" {
  command = plan
  assert {
    condition     = local.app_spec.env["MCP_TRANSPORT"] == "http" && local.app_spec.env["FW_ANALYST_ALLOWED_HOSTS"] == "4tanalyst.example.internal,4tanalyst.example.internal:*"
    error_message = "Without its host name allowed, every request is refused."
  }
  assert {
    condition     = local.app_spec.probe_type == "tcp" && local.app_spec.port == 8000
    error_message = "It has no health page."
  }
}

run "credentials_come_from_a_secret_and_data_is_kept" {
  command = plan
  assert {
    condition     = local.app_spec.secret_files["/run/secrets-in/credentials.yaml"] == "credentials.yaml" && local.app_spec.env["CREDENTIALS_FILE"] == "${local.app_spec.data_mount_path}/credentials.yaml" && length(local.app_spec.secret_keys) == 0
    error_message = "Credentials are never in Terraform, and the app reads a private copy."
  }
  assert {
    condition     = local.app_spec.env["DATA_DIR"] == local.app_spec.data_mount_path && local.app_spec.env["FEEDBACK_DB"] == "${local.app_spec.data_mount_path}/feedback.db"
    error_message = "Data and feedback must survive a restart."
  }
}

run "your_policy_and_zone_files_are_mounted" {
  command = plan
  variables {
    policy_db_file = "tests/app.tftest.hcl"
    zone_map_file  = "tests/app.tftest.hcl"
  }
  assert {
    condition     = contains(keys(local.app_spec.config_files), "/opt/4tanalyst/standards_mcp/policy_db.json") && local.app_spec.env["ZONE_MAP_FILE"] == "/opt/4tanalyst/device_zone_map.yaml"
    error_message = "You supply these."
  }
}
