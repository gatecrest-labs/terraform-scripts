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
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/4thealth:1a2b3c4"
  hostname   = "4thealth.example.internal"
  fmg_host   = "fmg.example.internal"
}

run "one_worker_so_scheduled_jobs_run_once" {
  command = plan
  assert {
    condition     = local.app_spec.command[index(local.app_spec.command, "--workers") + 1] == "1" && !contains(local.app_spec.command, "--certfile")
    error_message = "Each worker would start its own schedulers; HTTPS ends at the entry point."
  }
  assert {
    condition     = local.app_spec.env["TRUSTED_PROXY_COUNT"] == "1" && local.app_spec.env["COOKIE_SECURE"] == "true" && local.app_spec.env["FMG_PRIMARY_HOST"] == "fmg.example.internal"
    error_message = "Settings behind the entry point."
  }
  assert {
    condition     = toset(local.app_spec.secret_keys) == toset(["SECRET_KEY", "FMG_API_TOKEN"])
    error_message = "Required secrets."
  }
}

run "everything_the_app_writes_is_kept" {
  command = plan
  assert {
    condition = alltrue([for f in [
      "users.json", "groups.json", "policy_db.json", "app_settings.json", "api_tokens.json", "smtp_config.json",
      "backup_config.json", "config_diff_jobs.json", "device_review_jobs.json", "rule_hygiene_jobs.json",
      "nat_report_jobs.json", "rule_policy_jobs.json", "package_change_alerts.json", "summary_history.json",
      "map_regions.json",
    ] : contains(keys(local.app_spec.file_mounts), "/app/${f}")])
    error_message = "A written file is missing."
  }
  assert {
    condition     = toset(local.app_spec.linked_files) == toset(["/app/login_events.db", "/app/host_metrics.db"]) && local.app_spec.linked_dirs == ["/app/backups"]
    error_message = "Databases and backups must be on the disk."
  }
}

run "your_own_standards_replace_the_built_in_ones" {
  command = plan
  variables {
    naming_file            = "tests/app.tftest.hcl"
    use_infra_targets_file = true
  }
  assert {
    condition     = keys(local.app_spec.config_files) == ["/app/app/planner/data/naming.yaml"] && local.app_spec.secret_files["/app/infra_targets.json"] == "infra_targets.json"
    error_message = "This app reads its standards from app/planner/data."
  }
}
