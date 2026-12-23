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
  image      = "us-central1-docker.pkg.dev/example-project/gatecrest/4tlog:1a2b3c4"
  hostname   = "4tlog.example.internal"
}
run "web_and_collector_share_the_data_disk" {
  command = plan
  assert {
    condition     = local.app_spec.extra_containers["collector"].command == ["python", "-m", "app.collector"] && local.app_spec.env["DATA_DIR"] == local.app_spec.data_mount_path
    error_message = "The collector polls, and both processes use the same databases."
  }
  assert {
    condition     = toset(local.app_spec.secret_keys) == toset(["SECRET_KEY"]) && local.app_spec.env["TRUSTED_PROXY_COUNT"] == "1" && local.app_spec.env["COOKIE_SECURE"] == "true"
    error_message = "Traefik takes the place of the app's Nginx."
  }
}

run "everything_the_app_writes_is_kept" {
  command = plan
  assert {
    condition     = toset(keys(local.app_spec.file_mounts)) == toset(["/app/users.json", "/app/groups.json", "/app/faz_targets.json", "/app/app_settings.json", "/app/api_tokens.json"]) && local.app_spec.file_mounts["/app/faz_targets.json"] == "[]"
    error_message = "A written file is missing."
  }
}

run "demo_mode_is_one_process_with_no_secrets" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition     = length(local.app_spec.extra_containers) == 0 && length(local.app_spec.secret_keys) == 0 && local.app_spec.env["DEMO_MODE"] == "true"
    error_message = "Demo polls in the web process."
  }
}

run "demo_data_stays_apart_from_real_history" {
  command = plan
  variables {
    demo_mode = true
  }
  assert {
    condition     = local.app_spec.env["DATA_DIR"] == "/app/data/demo"
    error_message = "Invented figures must not end up in the real databases."
  }
}
