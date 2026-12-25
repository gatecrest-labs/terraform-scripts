provider "azurerm" {
  subscription_id = var.subscription_id
  features {}
}

data "azurerm_kubernetes_cluster" "this" {
  name                = var.cluster_name
  resource_group_name = var.resource_group_name
}

locals {
  cluster = data.azurerm_kubernetes_cluster.this.kube_config[0]

  traefik_values = {
    ingressClass = { enabled = true, isDefaultClass = true, name = "traefik" }

    service = {
      annotations = {
        "service.beta.kubernetes.io/azure-load-balancer-internal" = "true"
        "service.beta.kubernetes.io/azure-load-balancer-ipv4"     = var.ingress_ip
      }
      spec = {
        type = "LoadBalancer"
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
  host                   = local.cluster.host
  client_certificate     = base64decode(local.cluster.client_certificate)
  client_key             = base64decode(local.cluster.client_key)
  cluster_ca_certificate = base64decode(local.cluster.cluster_ca_certificate)
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster.host
    client_certificate     = base64decode(local.cluster.client_certificate)
    client_key             = base64decode(local.cluster.client_key)
    cluster_ca_certificate = base64decode(local.cluster.cluster_ca_certificate)
  }
}

# Disks outlive the app that used them, so a destroy does not lose data.
resource "kubernetes_storage_class_v1" "retain" {
  metadata {
    name = "gatecrest-retain"
  }
  storage_provisioner    = "disk.csi.azure.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true
  parameters = {
    skuName = "StandardSSD_LRS"
    # Otherwise disks go in the cluster's own group and are deleted with the cluster.
    resourceGroup = var.disk_resource_group_name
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
