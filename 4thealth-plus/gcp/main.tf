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
  # One gunicorn worker in demo mode: without SECRET_KEY each worker would make its own.
  command = [
    "gunicorn", "--workers", var.demo_mode ? "1" : "2", "--threads", var.demo_mode ? "8" : "4",
    "--worker-class", "gthread", "--bind", "0.0.0.0:8100", "--timeout", "120",
    "--worker-tmp-dir", "/dev/shm", "--access-logfile", "-", "--error-logfile", "-", "wsgi:app",
  ]

  # Starting content for every file the app writes. An existing file is never replaced.
  objects = ["users", "groups", "app_settings", "smtp_config", "log_source_config", "executive_briefing", "backup_config"]
  lists = [
    "config_diff_jobs", "device_review_jobs", "rule_hygiene_jobs", "nat_report_jobs",
    "rule_policy_jobs", "package_change_alerts", "summary_history",
  ]
  # The app treats an unreadable file here the same as a missing one, so start them empty.
  blanks = ["license_status", "device_backup", "map_regions"]

  file_mounts = merge(
    { for n in local.objects : "/app/${n}.json" => "{}" },
    { for n in local.lists : "/app/${n}.json" => "[]" },
    { for n in local.blanks : "/app/${n}.json" => "" },
    {
      "/app/api_tokens.json" = jsonencode({ tokens = [] })
      # Edited from the Admin page. naming_file is only what it starts with.
      "/app/naming.yaml"    = var.naming_file == null ? local.default_naming : file(var.naming_file)
      "/app/policy_db.json" = jsonencode({ zones = {}, policies = [] })
      # The default backup folder is not writable in the container.
      "/app/backup_config.json" = jsonencode({ backup_dir = "/app/data/backups" })
    },
  )

  # The app's image has no standards files. These are copies of its examples.
  default_naming = file("${path.module}/defaults/naming.yaml")

  # Read-only settings. The example naming file is what "Reset to defaults" copies.
  config_files = merge(
    {
      "/app/naming.example.yaml"      = local.default_naming
      "/app/review_requirements.yaml" = var.review_requirements_file == null ? file("${path.module}/defaults/review_requirements.yaml") : file(var.review_requirements_file)
    },
    var.protocol_severity_file == null ? {} : { "/app/protocol_severity.json" = file(var.protocol_severity_file) },
    var.ca_certificate_file == null ? {} : { "/app/ca.pem" = file(var.ca_certificate_file) },
  )

  env = merge(
    {
      COOKIE_SECURE       = "true"
      TRUSTED_PROXY_COUNT = "1"
      COLLECTOR_DB_PATH   = "/app/data/collector_state.db"
      RUN_SCHEDULERS      = var.demo_mode ? "inline" : "off"
    },
    var.ca_certificate_file == null ? {} : { REQUESTS_CA_BUNDLE = "/app/ca.pem" },
    var.extra_env,
    var.demo_mode ? { DEMO_MODE = "true" } : { FMG_PRIMARY_HOST = var.fmg_host },
  )

  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  app_spec = {
    port            = 8100
    health_path     = "/api/health"
    run_as_uid      = 999
    data_mount_path = "/app/data"
    command         = local.command
    env             = local.env
    file_mounts     = local.file_mounts
    linked_files    = [for n in ["login_events", "host_metrics", "ai_usage", "psirt"] : "/app/${n}.db"]
    linked_dirs     = ["/app/backups", "/app/.demo-data"]
    config_files    = local.config_files
    secret_files    = var.use_infra_targets_file ? { "/app/infra_targets.json" = "infra_targets.json" } : {}
    secret_keys     = var.demo_mode ? [] : concat(["SECRET_KEY", "FMG_API_TOKEN"], var.extra_secret_keys)
    extra_containers = {
      for name, command in { collector = ["python", "-m", "app.collector"] } :
      name => { command = command, env = { RUN_SCHEDULERS = "inline" } } if !var.demo_mode
    }
  }
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  host_aliases = length(var.app_hostnames) == 0 ? {} : {
    (data.kubernetes_service_v1.entry_point[0].spec[0].cluster_ip) = var.app_hostnames
  }

  name             = "4thealth-plus"
  image            = var.image
  hostname         = var.hostname
  data_size        = var.data_size
  data_volume_name = var.data_volume_name

  port             = local.app_spec.port
  health_path      = local.app_spec.health_path
  run_as_uid       = local.app_spec.run_as_uid
  data_mount_path  = local.app_spec.data_mount_path
  command          = local.app_spec.command
  env              = local.app_spec.env
  file_mounts      = local.app_spec.file_mounts
  linked_files     = local.app_spec.linked_files
  linked_dirs      = local.app_spec.linked_dirs
  config_files     = local.app_spec.config_files
  secret_files     = local.app_spec.secret_files
  secret_keys      = local.app_spec.secret_keys
  extra_containers = local.app_spec.extra_containers
}
