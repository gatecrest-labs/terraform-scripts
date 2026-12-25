mock_provider "azurerm" {
  mock_data "azurerm_kubernetes_cluster" {
    defaults = {
      kube_config = [{
        host                   = "https://192.0.2.1"
        client_certificate     = "ZXhhbXBsZQ=="
        client_key             = "ZXhhbXBsZQ=="
        cluster_ca_certificate = "ZXhhbXBsZQ=="
      }]
    }
  }
}
mock_provider "kubernetes" {}

variables {
  subscription_id = "11111111-1111-1111-1111-111111111111"
  image           = "exampleacr1a2b.azurecr.io/chkhealth:1a2b3c4"
  hostname        = "chkhealth.example.internal"
}

run "demo_mode_needs_no_servers_or_secrets" {
  command = plan

  variables {
    demo_mode = true
  }

  assert {
    condition     = local.env["DEMO_MODE"] == "true" && local.env["DEMO_DATA_DIR"] == "/app/data/demo"
    error_message = "Demo settings are missing."
  }
  assert {
    condition     = output.secret_name == null
    error_message = "Demo mode needs no secret."
  }
}

run "real_mode_needs_its_secrets" {
  command = plan

  variables {
    mds_primary = "mds.example.internal"
  }

  assert {
    condition     = toset(local.secret_keys) == toset(["SECRET_KEY", "CP_API_KEY"])
    error_message = "SECRET_KEY and CP_API_KEY are required."
  }
  assert {
    condition     = local.env["CP_MDS_PRIMARY"] == "mds.example.internal" && !contains(keys(local.env), "DEMO_MODE")
    error_message = "Management server must be passed through."
  }
  assert {
    condition     = local.env["CONFIG_DELTA_JOBS_FILE"] == "/app/data/config_delta_jobs.json" && local.env["RULE_HYGIENE_JOBS_FILE"] == "/app/data/rule_hygiene_jobs.json"
    error_message = "Scheduled jobs must be saved on the data disk."
  }
  assert {
    condition     = local.env["COOKIE_SECURE"] == "true"
    error_message = "Cookies must be secure behind HTTPS."
  }
  assert {
    condition     = output.secret_name == "chkhealth-secrets"
    error_message = "Secret name is wrong."
  }
}

run "real_mode_without_a_management_server_is_rejected" {
  command = plan

  expect_failures = [var.mds_primary]
}

run "app_settings" {
  command = plan

  variables {
    demo_mode = true
  }

  assert {
    condition     = local.app.port == 8080 && local.app.health_path == "/healthz" && local.app.run_as_uid == 1000 && local.app.data_mount_path == "/app/data"
    error_message = "Settings must match the chkHealth image."
  }
}

run "mail_settings_can_come_from_a_secret" {
  command = plan
  variables {
    mds_primary   = "mds.example.internal"
    use_smtp_file = true
  }
  assert {
    condition     = local.app_spec.secret_files["/app/smtp_config.json"] == "smtp_config.json"
    error_message = "chkHealth only reads its mail settings from this file."
  }
}

run "example_image_is_rejected_here" {
  command = plan

  variables {
    demo_mode = true
    image     = "yourregistry.azurecr.io/chkhealth:abc1234"
  }

  expect_failures = [var.image]
}
