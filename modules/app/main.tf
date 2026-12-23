locals {
  labels = {
    "app.kubernetes.io/name"       = var.name
    "app.kubernetes.io/managed-by" = "terraform"
  }
  selector    = { "app.kubernetes.io/name" = var.name }
  secret_name = length(var.secret_keys) > 0 ? "${var.name}-secrets" : null
}

resource "kubernetes_namespace_v1" "this" {
  metadata {
    name   = var.name
    labels = local.labels
  }
}

resource "kubernetes_config_map_v1" "this" {
  metadata {
    name      = "${var.name}-config"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }
  data = var.env
}

resource "kubernetes_persistent_volume_claim_v1" "this" {
  metadata {
    name      = "${var.name}-data"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }
  spec {
    access_modes       = ["ReadWriteOnce"]
    storage_class_name = var.storage_class
    volume_name        = var.data_volume_name
    resources {
      requests = { storage = var.data_size }
    }
  }

  # The disk is only created once a pod is scheduled.
  wait_until_bound = false
}

resource "kubernetes_deployment_v1" "this" {
  metadata {
    name      = var.name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }

  spec {
    replicas = 1

    strategy {
      type = "Recreate"
    }

    selector {
      match_labels = local.selector
    }

    template {
      metadata {
        labels = local.labels
        annotations = {
          "checksum/config" = sha256(jsonencode(var.env))
        }
      }

      spec {
        automount_service_account_token = false
        enable_service_links            = false

        # The images are built for amd64. GKE Autopilot adds this itself if it is missing.
        toleration {
          key      = "kubernetes.io/arch"
          operator = "Equal"
          value    = "amd64"
          effect   = "NoSchedule"
        }

        security_context {
          run_as_non_root = true
          run_as_user     = var.run_as_uid
          run_as_group    = var.run_as_uid
          fs_group        = var.run_as_uid
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        container {
          name  = var.name
          image = var.image

          port {
            name           = "http"
            container_port = var.port
          }

          env_from {
            config_map_ref {
              name = kubernetes_config_map_v1.this.metadata[0].name
            }
          }

          # Created by scripts/set-secrets.sh. The pod waits until it exists.
          dynamic "env_from" {
            for_each = local.secret_name == null ? [] : [local.secret_name]
            content {
              secret_ref {
                name = env_from.value
              }
            }
          }

          volume_mount {
            name       = "data"
            mount_path = var.data_mount_path
          }

          resources {
            requests = {
              cpu                 = var.resources.cpu_request
              memory              = var.resources.memory_request
              "ephemeral-storage" = var.resources.ephemeral_storage
            }
            limits = {
              cpu                 = var.resources.cpu_limit
              memory              = var.resources.memory_limit
              "ephemeral-storage" = var.resources.ephemeral_storage
            }
          }

          readiness_probe {
            http_get {
              path = var.health_path
              port = "http"
            }
            initial_delay_seconds = 10
            period_seconds        = 15
          }

          liveness_probe {
            http_get {
              path = var.health_path
              port = "http"
            }
            initial_delay_seconds = 30
            period_seconds        = 30
          }

          security_context {
            allow_privilege_escalation = false
            capabilities {
              drop = ["ALL"]
            }
          }
        }

        volume {
          name = "data"
          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.this.metadata[0].name
          }
        }
      }
    }
  }

  wait_for_rollout = false

  # Written by the cluster or by "kubectl rollout restart", not by this module.
  lifecycle {
    ignore_changes = [
      metadata[0].annotations["autopilot.gke.io/resource-adjustment"],
      metadata[0].annotations["autopilot.gke.io/warden-version"],
      spec[0].template[0].metadata[0].annotations["kubectl.kubernetes.io/restartedAt"],
    ]
  }
}

resource "kubernetes_service_v1" "this" {
  metadata {
    name      = var.name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }
  spec {
    type     = "ClusterIP"
    selector = local.selector
    port {
      name        = "http"
      port        = var.port
      target_port = "http"
    }
  }
}

resource "kubernetes_ingress_v1" "this" {
  metadata {
    name      = var.name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
    annotations = {
      "traefik.ingress.kubernetes.io/router.entrypoints" = "websecure"
      "traefik.ingress.kubernetes.io/router.tls"         = "true"
    }
  }
  spec {
    ingress_class_name = var.ingress_class
    rule {
      host = var.hostname
      http {
        path {
          path      = "/"
          path_type = "Prefix"
          backend {
            service {
              name = kubernetes_service_v1.this.metadata[0].name
              port {
                name = "http"
              }
            }
          }
        }
      }
    }
  }
}

# Inbound only: the apps must still reach the systems they monitor.
resource "kubernetes_network_policy_v1" "this" {
  metadata {
    name      = var.name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = local.selector
    }
    policy_types = ["Ingress"]
    ingress {
      ports {
        port     = tostring(var.port)
        protocol = "TCP"
      }
      dynamic "from" {
        for_each = concat([var.ingress_namespace], var.allowed_client_namespaces)
        content {
          namespace_selector {
            match_labels = { "kubernetes.io/metadata.name" = from.value }
          }
        }
      }
    }
  }
}
