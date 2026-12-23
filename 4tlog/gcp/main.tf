provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_client_config" "this" {}

data "google_container_cluster" "this" {
  name     = var.cluster_name
  location = var.region
}

provider "kubernetes" {
  host                   = "https://${data.google_container_cluster.this.endpoint}"
  token                  = data.google_client_config.this.access_token
  cluster_ca_certificate = base64decode(data.google_container_cluster.this.master_auth[0].cluster_ca_certificate)
}

locals {
  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  # The image's own start command already serves plain HTTP with one worker.
  app_spec = {
    port            = 8100
    health_path     = "/login"
    run_as_uid      = 999
    data_mount_path = "/app/data"
    env = merge(
      { COOKIE_SECURE = "true", TRUSTED_PROXY_COUNT = "1", DATA_DIR = "/app/data" },
      var.extra_env,
      # Demo databases go apart, so invented figures never reach your history.
      var.demo_mode ? { DEMO_MODE = "true", DATA_DIR = "/app/data/demo" } : {},
    )

    # Starting content for every file the app writes. An existing file is never replaced.
    file_mounts = {
      "/app/users.json"        = "{}"
      "/app/groups.json"       = "{}"
      "/app/app_settings.json" = "{}"
      "/app/faz_targets.json"  = "[]"
      "/app/api_tokens.json"   = jsonencode({ tokens = [] })
    }

    config_files = var.sso_public_key_file == null ? {} : { "/app/sso_public_key.pem" = file(var.sso_public_key_file) }
    secret_keys  = var.demo_mode ? [] : concat(["SECRET_KEY"], var.extra_secret_keys)
    extra_containers = {
      for name, command in { collector = ["python", "-m", "app.collector"] } :
      name => { command = command, env = {} } if !var.demo_mode
    }
  }
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  name             = "4tlog"
  image            = var.image
  hostname         = var.hostname
  data_size        = var.data_size
  data_volume_name = var.data_volume_name

  port             = local.app_spec.port
  health_path      = local.app_spec.health_path
  run_as_uid       = local.app_spec.run_as_uid
  data_mount_path  = local.app_spec.data_mount_path
  env              = local.app_spec.env
  file_mounts      = local.app_spec.file_mounts
  config_files     = local.app_spec.config_files
  secret_keys      = local.app_spec.secret_keys
  extra_containers = local.app_spec.extra_containers
}
