provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}

data "azurerm_kubernetes_cluster" "this" {
  name                = var.cluster_name
  resource_group_name = var.resource_group_name
}

provider "kubernetes" {
  host                   = data.azurerm_kubernetes_cluster.this.kube_config[0].host
  client_certificate     = base64decode(data.azurerm_kubernetes_cluster.this.kube_config[0].client_certificate)
  client_key             = base64decode(data.azurerm_kubernetes_cluster.this.kube_config[0].client_key)
  cluster_ca_certificate = base64decode(data.azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)
}

locals {
  app = {
    port            = 8080
    health_path     = "/healthz"
    run_as_uid      = 1000
    data_mount_path = "/app/data"
  }

  mode_env = var.demo_mode ? {
    DEMO_MODE     = "true"
    DEMO_DATA_DIR = "/app/data/demo"
    } : {
    CP_MDS_PRIMARY = var.mds_primary
    # The app writes these beside its code by default, where it cannot.
    CONFIG_DELTA_JOBS_FILE = "/app/data/config_delta_jobs.json"
    RULE_HYGIENE_JOBS_FILE = "/app/data/rule_hygiene_jobs.json"
  }

  env = merge({ COOKIE_SECURE = "true" }, var.extra_env, local.mode_env)

  secret_keys = var.demo_mode ? [] : concat(["SECRET_KEY", "CP_API_KEY"], var.extra_secret_keys)

  # What the module is given. scripts/smoke.py reads it too, to run the app the same way.
  app_spec = merge(local.app, {
    env          = local.env
    secret_files = var.use_smtp_file ? { "/app/smtp_config.json" = "smtp_config.json" } : {}
  })
}

module "app" {
  source = "../../modules/app"

  resources = var.resources

  name                      = "chkhealth"
  image                     = var.image
  hostname                  = var.hostname
  port                      = local.app_spec.port
  health_path               = local.app_spec.health_path
  run_as_uid                = local.app_spec.run_as_uid
  data_mount_path           = local.app_spec.data_mount_path
  data_size                 = var.data_size
  data_volume_name          = var.data_volume_name
  env                       = local.app_spec.env
  secret_keys               = local.secret_keys
  secret_files              = local.app_spec.secret_files
  allowed_client_namespaces = var.allowed_client_namespaces
}
