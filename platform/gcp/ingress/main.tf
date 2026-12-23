provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_client_config" "this" {}

data "google_container_cluster" "this" {
  name     = var.cluster_name
  location = var.region
}

locals {
  cluster_host = "https://${data.google_container_cluster.this.endpoint}"
  cluster_ca   = base64decode(data.google_container_cluster.this.master_auth[0].cluster_ca_certificate)

  traefik_values = {
    ingressClass = { enabled = true, isDefaultClass = true, name = "traefik" }

    service = {
      annotations = { "networking.gke.io/load-balancer-type" = "Internal" }
      spec = {
        type           = "LoadBalancer"
        loadBalancerIP = var.ingress_ip
        # Keeps the user's address, which apps use for lockouts and audit logs.
        externalTrafficPolicy = "Local"
      }
    }

    ports = {
      web = {
        http = {
          redirections = {
            entryPoint = { to = "websecure", scheme = "https", permanent = true }
          }
        }
      }
    }

    # Served for every app, so one wildcard certificate covers them all.
    tlsStore = {
      default = { defaultCertificate = { secretName = var.tls_secret_name } }
    }

    resources = {
      requests = { cpu = "100m", memory = "128Mi" }
      limits   = { cpu = "500m", memory = "256Mi" }
    }
  }
}

provider "kubernetes" {
  host                   = local.cluster_host
  token                  = data.google_client_config.this.access_token
  cluster_ca_certificate = local.cluster_ca
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster_host
    token                  = data.google_client_config.this.access_token
    cluster_ca_certificate = local.cluster_ca
  }
}

# Disks outlive the app that used them, so a destroy does not lose data.
resource "kubernetes_storage_class_v1" "retain" {
  metadata {
    name = "gatecrest-retain"
  }
  storage_provisioner    = "pd.csi.storage.gke.io"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true
  parameters = {
    type = "pd-balanced"
  }
}

resource "helm_release" "traefik" {
  name             = "traefik"
  namespace        = "traefik"
  create_namespace = true
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = var.chart_version
  timeout          = 900
  values           = [yamlencode(local.traefik_values)]
}
