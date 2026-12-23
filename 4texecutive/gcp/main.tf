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

# The entry point's address inside the cluster.
data "kubernetes_service_v1" "entry_point" {
  count = length(var.app_hostnames) == 0 ? 0 : 1

  metadata {
    name      = "traefik"
    namespace = "traefik"
  }
}

locals {
  # The data disk covers the image's config/examples, so the starter files are supplied here.
  # The app copies each to the disk the first time only.
  examples = {
    users        = { users = [] }
    sources      = { sources = [] }
    app_settings = {}
    groups = {
      executives     = { members = ["admin"], allowed_tabs = ["dashboard"] }
      administrators = { members = ["admin"], allowed_tabs = ["dashboard", "admin"] }
    }
  }

  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  app_spec = {
    port            = 8200
    health_path     = "/login"
    run_as_uid      = 1000
    data_mount_path = "/app/config"
    command         = ["gunicorn", "--bind", "0.0.0.0:8200", "--workers", "1", "--worker-tmp-dir", "/dev/shm", "--access-logfile", "-", "wsgi:app"]
    env = merge(
      { COOKIE_SECURE = "true" },
      var.ca_certificate_file == null ? {} : { REQUESTS_CA_BUNDLE = "/app/ca.pem" },
      var.extra_env,
    )
    linked_files = ["/app/metrics.db"]
    linked_dirs  = ["/app/generated"]
    config_files = merge(
      { for name, content in local.examples : "/app/config/examples/${name}.example.json" => jsonencode(content) },
      var.ca_certificate_file == null ? {} : { "/app/ca.pem" = file(var.ca_certificate_file) },
    )
    secret_keys = concat(["SECRET_KEY"], var.extra_secret_keys)
  }
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  name             = "4texecutive"
  image            = var.image
  hostname         = var.hostname
  data_size        = var.data_size
  data_volume_name = var.data_volume_name

  host_aliases = length(var.app_hostnames) == 0 ? {} : {
    (data.kubernetes_service_v1.entry_point[0].spec[0].cluster_ip) = var.app_hostnames
  }

  port            = local.app_spec.port
  health_path     = local.app_spec.health_path
  run_as_uid      = local.app_spec.run_as_uid
  data_mount_path = local.app_spec.data_mount_path
  command         = local.app_spec.command
  env             = local.app_spec.env
  linked_files    = local.app_spec.linked_files
  linked_dirs     = local.app_spec.linked_dirs
  config_files    = local.app_spec.config_files
  secret_keys     = local.app_spec.secret_keys
}
