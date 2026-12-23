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
  data = "/opt/4tanalyst/data"

  optional_files = {
    "/opt/4tanalyst/standards_mcp/policy_db.json" = var.policy_db_file
    "/opt/4tanalyst/device_zone_map.yaml"         = var.zone_map_file
  }

  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  app_spec = {
    port            = 8000
    probe_type      = "tcp"
    health_path     = "/admin/login" # only the local smoke test uses it
    run_as_uid      = 1000
    data_mount_path = local.data
    command         = ["sh", "-c", file("${path.module}/start.sh"), "start", "python", "-m", "fwanalyst_server"]
    env = merge(
      var.zone_map_file == null ? {} : { ZONE_MAP_FILE = "/opt/4tanalyst/device_zone_map.yaml" },
      var.extra_env,
      {
        MCP_TRANSPORT            = "http"
        FASTMCP_HOST             = "0.0.0.0"
        FASTMCP_PORT             = "8000"
        DATA_DIR                 = local.data
        FEEDBACK_DB              = "${local.data}/feedback.db"
        CREDS_SOURCE             = "/run/secrets-in/credentials.yaml"
        CREDENTIALS_FILE         = "${local.data}/credentials.yaml"
        FW_ANALYST_ALLOWED_HOSTS = "${var.hostname},${var.hostname}:*"
      },
    )
    config_files = { for path, source in local.optional_files : path => file(source) if source != null }
    secret_files = { "/run/secrets-in/credentials.yaml" = "credentials.yaml" }
    secret_keys  = []
  }
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  name             = "4tanalyst"
  image            = var.image
  hostname         = var.hostname
  data_size        = var.data_size
  data_volume_name = var.data_volume_name

  port            = local.app_spec.port
  probe_type      = local.app_spec.probe_type
  run_as_uid      = local.app_spec.run_as_uid
  data_mount_path = local.app_spec.data_mount_path
  command         = local.app_spec.command
  env             = local.app_spec.env
  config_files    = local.app_spec.config_files
  secret_files    = local.app_spec.secret_files
  secret_keys     = local.app_spec.secret_keys
}
