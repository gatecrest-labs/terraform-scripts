provider "aws" {
  region = var.region

  default_tags {
    tags = { project = var.cluster_name }
  }
}

data "aws_eks_cluster" "this" {
  name = var.cluster_name
}

data "aws_eks_cluster_auth" "this" {
  name = var.cluster_name
}

data "aws_eks_node_group" "this" {
  cluster_name    = var.cluster_name
  node_group_name = var.cluster_name
}

data "aws_subnet" "ingress" {
  vpc_id = data.aws_eks_cluster.this.vpc_config[0].vpc_id

  filter {
    name   = "tag:Name"
    values = ["${var.cluster_name}-ingress"]
  }
}

data "aws_vpc" "this" {
  id = data.aws_eks_cluster.this.vpc_config[0].vpc_id
}

locals {
  cluster_host = data.aws_eks_cluster.this.endpoint
  cluster_ca   = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)

  # Fixed ports on the nodes that the load balancer forwards to.
  listeners = {
    web       = { port = 80, node_port = 30080 }
    websecure = { port = 443, node_port = 30443 }
  }

  traefik_values = {
    ingressClass = { enabled = true, isDefaultClass = true, name = "traefik" }

    service = {
      spec = {
        type = "NodePort"
        # Keeps the user's address, which apps use for lockouts and audit logs.
        externalTrafficPolicy = "Local"
      }
    }

    ports = {
      web = {
        nodePort = local.listeners.web.node_port
        http = {
          redirections = {
            entryPoint = { to = "websecure", scheme = "https", permanent = true }
          }
        }
      }
      websecure = {
        nodePort = local.listeners.websecure.node_port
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
  token                  = data.aws_eks_cluster_auth.this.token
  cluster_ca_certificate = local.cluster_ca
}

provider "helm" {
  kubernetes = {
    host                   = local.cluster_host
    token                  = data.aws_eks_cluster_auth.this.token
    cluster_ca_certificate = local.cluster_ca
  }
}

# Disks outlive the app that used them, so a destroy does not lose data.
resource "kubernetes_storage_class_v1" "retain" {
  metadata {
    name = "gatecrest-retain"
  }
  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true
  parameters = {
    type      = "gp3"
    encrypted = "true"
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
