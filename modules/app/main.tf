locals {
  labels = {
    "app.kubernetes.io/name"       = var.name
    "app.kubernetes.io/managed-by" = "terraform"
  }
  selector = { "app.kubernetes.io/name" = var.name }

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
  secret_name      = length(var.secret_keys) > 0 ? "${var.name}-secrets" : null
  file_secret_name = length(var.secret_files) > 0 ? "${var.name}-files" : null

  # Service names must start with a letter; app names such as 4thealth do not.
  service_name = can(regex("^[a-z]", var.name)) ? var.name : "app-${var.name}"

  links = concat(
    [for path in var.linked_files : "file:${path}"],
    [for path in var.linked_dirs : "dir:${path}"],
  )
  link_wrapper = length(local.links) == 0 ? [] : concat(
    ["sh", "-c", file("${path.module}/link.sh"), "link", var.data_mount_path],
    local.links,
    ["--"],
  )

  containers = concat(
    [{ name = var.name, command = concat(local.link_wrapper, var.command), env = {}, web = true }],
    [for name, c in var.extra_containers : { name = name, command = concat(local.link_wrapper, c.command), env = c.env, web = false }],
  )

  mounts = concat(
    [{ volume = "data", path = var.data_mount_path, sub_path = null, read_only = false }],
    [for path in keys(var.file_mounts) : { volume = "data", path = path, sub_path = ".files/${basename(path)}", read_only = false }],
    [for path in keys(var.config_files) : { volume = "config", path = path, sub_path = basename(path), read_only = true }],
    [for path, key in var.secret_files : { volume = "secret-files", path = path, sub_path = key, read_only = true }],
  )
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

resource "kubernetes_config_map_v1" "seed" {
  count = length(var.file_mounts) > 0 ? 1 : 0

  metadata {
    name      = "${var.name}-seed"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }
  data = { for path, content in var.file_mounts : basename(path) => content }
}

resource "kubernetes_config_map_v1" "files" {
  count = length(var.config_files) > 0 ? 1 : 0

  metadata {
    name      = "${var.name}-files"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.labels
  }
  data = { for path, content in var.config_files : basename(path) => content }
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
          # Restarts the pod when settings change.
          "checksum/config" = length(var.config_files) > 0 ? sha256(jsonencode([var.env, var.config_files])) : sha256(jsonencode(var.env))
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

        dynamic "host_aliases" {
          for_each = var.host_aliases
          content {
            ip        = host_aliases.key
            hostnames = host_aliases.value
          }
        }

        dynamic "init_container" {
          for_each = length(var.file_mounts) > 0 ? [1] : []
          content {
            name    = "seed"
            image   = var.image
            command = ["sh", "-c", file("${path.module}/seed.sh"), "seed", "/seed", "/vol/.files"]

            volume_mount {
              name       = "data"
              mount_path = "/vol"
            }
            volume_mount {
              name       = "seed"
              mount_path = "/seed"
              read_only  = true
            }

            resources {
              requests = local.requests
              limits   = local.limits
            }

            security_context {
              allow_privilege_escalation = false
              capabilities {
                drop = ["ALL"]
              }
            }
          }
        }

        dynamic "container" {
          for_each = local.containers
          content {
            name    = container.value.name
            image   = var.image
            command = length(container.value.command) > 0 ? container.value.command : null

            dynamic "port" {
              for_each = container.value.web ? [1] : []
              content {
                name           = "http"
                container_port = var.port
              }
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

            dynamic "env" {
              for_each = container.value.env
              content {
                name  = env.key
                value = env.value
              }
            }

            dynamic "volume_mount" {
              for_each = local.mounts
              content {
                name       = volume_mount.value.volume
                mount_path = volume_mount.value.path
                sub_path   = volume_mount.value.sub_path
                read_only  = volume_mount.value.read_only
              }
            }

            resources {
              requests = local.requests
              limits   = local.limits
            }

            dynamic "readiness_probe" {
              for_each = container.value.web ? [1] : []
              content {
                dynamic "http_get" {
                  for_each = var.probe_type == "http" ? [1] : []
                  content {
                    path = var.health_path
                    port = "http"
                  }
                }
                dynamic "tcp_socket" {
                  for_each = var.probe_type == "tcp" ? [1] : []
                  content {
                    port = "http"
                  }
                }
                initial_delay_seconds = 10
                period_seconds        = 15
              }
            }

            dynamic "liveness_probe" {
              for_each = container.value.web ? [1] : []
              content {
                dynamic "http_get" {
                  for_each = var.probe_type == "http" ? [1] : []
                  content {
                    path = var.health_path
                    port = "http"
                  }
                }
                dynamic "tcp_socket" {
                  for_each = var.probe_type == "tcp" ? [1] : []
                  content {
                    port = "http"
                  }
                }
                initial_delay_seconds = 30
                period_seconds        = 30
              }
            }

            security_context {
              allow_privilege_escalation = false
              capabilities {
                drop = ["ALL"]
              }
            }
          }
        }

        volume {
          name = "data"
          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.this.metadata[0].name
          }
        }

        dynamic "volume" {
          for_each = length(var.file_mounts) > 0 ? [1] : []
          content {
            name = "seed"
            config_map {
              name = kubernetes_config_map_v1.seed[0].metadata[0].name
            }
          }
        }

        dynamic "volume" {
          for_each = length(var.config_files) > 0 ? [1] : []
          content {
            name = "config"
            config_map {
              name = kubernetes_config_map_v1.files[0].metadata[0].name
            }
          }
        }

        # Created by scripts/set-secret-file.sh. The pod waits until it exists.
        dynamic "volume" {
          for_each = local.file_secret_name == null ? [] : [local.file_secret_name]
          content {
            name = "secret-files"
            secret {
              secret_name = volume.value
            }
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
    name      = local.service_name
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
