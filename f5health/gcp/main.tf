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
  optional_files = {
    "/app/config/devices.json"    = var.demo_mode ? null : var.devices_file
    "/app/config/advisories.yaml" = var.demo_mode ? null : var.advisories_file
  }

  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  app_spec = {
    port            = 8100
    health_path     = "/login"
    run_as_uid      = 999
    data_mount_path = "/app/data"
    # One worker, because the poll results are held in memory.
    command = [
      "gunicorn", "--workers", "1", "--threads", "8", "--worker-class", "gthread",
      "--bind", "0.0.0.0:8100", "--timeout", "120", "--worker-tmp-dir", "/dev/shm",
      "--access-logfile", "-", "--error-logfile", "-", "wsgi:app",
    ]
    env = merge(
      { COOKIE_SECURE = "true", TRUST_PROXY_HOPS = "1", USERS_FILE = "/app/data/users.json" },
      var.extra_env,
      var.demo_mode ? { DEMO_MODE = "true" } : merge(
        { DEVICES_FILE = "/app/config/devices.json" },
        var.advisories_file == null ? {} : { ADVISORIES_FILE = "/app/config/advisories.yaml" },
      ),
    )
    config_files = { for path, source in local.optional_files : path => file(source) if source != null }
    secret_keys  = concat(["SECRET_KEY"], var.demo_mode ? [] : ["BIGIP_USERNAME", "BIGIP_PASSWORD"], var.extra_secret_keys)
  }
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  name             = "f5health"
  image            = var.image
  hostname         = var.hostname
  data_size        = var.data_size
  data_volume_name = var.data_volume_name

  port            = local.app_spec.port
  health_path     = local.app_spec.health_path
  run_as_uid      = local.app_spec.run_as_uid
  data_mount_path = local.app_spec.data_mount_path
  command         = local.app_spec.command
  env             = local.app_spec.env
  config_files    = local.app_spec.config_files
  secret_keys     = local.app_spec.secret_keys
}
