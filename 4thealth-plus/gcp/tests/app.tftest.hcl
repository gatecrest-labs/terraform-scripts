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
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/4thealth-plus:1a2b3c4"
  hostname   = "4thealth.example.internal"
}

run "demo_mode_is_one_process_with_no_secrets" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition     = local.app_spec.env["DEMO_MODE"] == "true" && local.app_spec.env["RUN_SCHEDULERS"] == "inline" && length(local.app_spec.extra_containers) == 0
    error_message = "Demo runs its background jobs in the web process."
  }
  assert {
    condition     = contains(local.app_spec.command, "1") && local.app_spec.command[index(local.app_spec.command, "--workers") + 1] == "1" && length(local.app_spec.secret_keys) == 0
    error_message = "With one worker the random demo key is shared."
  }
}

run "real_mode_splits_web_and_collector" {
  command = plan
  variables {
    fmg_host = "fmg.example.internal"
  }
  assert {
    condition     = local.app_spec.env["RUN_SCHEDULERS"] == "off" && local.app_spec.extra_containers["collector"].env["RUN_SCHEDULERS"] == "inline"
    error_message = "Only the collector runs background jobs."
  }
  assert {
    condition     = toset(local.app_spec.secret_keys) == toset(["SECRET_KEY", "FMG_API_TOKEN"])
    error_message = "Required secrets."
  }
  assert {
    condition     = local.app_spec.env["TRUSTED_PROXY_COUNT"] == "1" && local.app_spec.env["COOKIE_SECURE"] == "true" && !contains(local.app_spec.command, "--certfile")
    error_message = "HTTPS ends at the entry point."
  }
}

run "everything_the_app_writes_is_kept" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition = alltrue([for f in [
      "users.json", "groups.json", "policy_db.json", "app_settings.json", "api_tokens.json", "smtp_config.json",
      "log_source_config.json", "config_diff_jobs.json", "device_review_jobs.json", "rule_hygiene_jobs.json",
      "nat_report_jobs.json", "rule_policy_jobs.json", "package_change_alerts.json", "executive_briefing.json",
      "summary_history.json", "license_status.json", "device_backup.json", "backup_config.json", "map_regions.json",
    ] : contains(keys(local.app_spec.file_mounts), "/app/${f}")])
    error_message = "A written file is missing."
  }
  assert {
    condition     = toset(local.app_spec.linked_files) == toset(["/app/login_events.db", "/app/host_metrics.db", "/app/ai_usage.db", "/app/psirt.db"]) && contains(local.app_spec.linked_dirs, "/app/.demo-data") && contains(local.app_spec.linked_dirs, "/app/backups")
    error_message = "Databases and written folders must be on the disk."
  }
  assert {
    condition     = jsondecode(local.app_spec.file_mounts["/app/policy_db.json"]) == { zones = {}, policies = [] }
    error_message = "An empty policy database still needs its two parts."
  }
}

run "real_mode_needs_a_fortimanager" {
  command         = plan
  expect_failures = [var.fmg_host]
}

run "targets_file_comes_from_a_secret" {
  command = plan
  variables {
    fmg_host               = "fmg.example.internal"
    use_infra_targets_file = true
  }
  assert {
    condition     = local.app_spec.secret_files["/app/infra_targets.json"] == "infra_targets.json"
    error_message = "It holds tokens, so it must come from a secret."
  }
}

run "naming_standards_can_be_edited_and_are_kept" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition     = strcontains(local.app_spec.file_mounts["/app/naming.yaml"], "platforms:") && !contains(keys(local.app_spec.config_files), "/app/naming.yaml")
    error_message = "The Admin page writes naming.yaml, so it lives on the disk with a usable starting content."
  }
  assert {
    condition     = contains(keys(local.app_spec.config_files), "/app/naming.example.yaml") && strcontains(local.app_spec.config_files["/app/review_requirements.yaml"], "risk_levels:")
    error_message = "Reset to defaults and the review requirements need their files."
  }
}

run "tlog_is_reached_through_the_entry_point_with_your_certificate" {
  command = plan
  variables {
    fmg_host            = "fmg.example.internal"
    app_hostnames       = ["4tlog.example.internal"]
    ca_certificate_file = "tests/app.tftest.hcl"
  }
  assert {
    condition     = jsonencode(module.app.host_aliases) == jsonencode({ "10.0.0.10" = ["4tlog.example.internal"] })
    error_message = "The pod cannot look up your internal names by itself."
  }
  assert {
    condition     = local.app_spec.env["REQUESTS_CA_BUNDLE"] == "/app/ca.pem" && contains(keys(local.app_spec.config_files), "/app/ca.pem")
    error_message = "Verification stays on, with your certificate trusted."
  }
}

run "nothing_changes_without_other_apps" {
  command = plan
  variables {
    fmg_host = "fmg.example.internal"
  }
  assert {
    condition     = length(module.app.host_aliases) == 0 && !contains(keys(local.app_spec.env), "REQUESTS_CA_BUNDLE")
    error_message = "The usual list of trusted authorities is kept."
  }
}
