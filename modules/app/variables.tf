variable "name" {
  description = "App name. Used for the namespace and every object in it."
  type        = string
}

variable "image" {
  description = "Full container image reference, including a tag or digest."
  type        = string
}

variable "port" {
  description = "Port the app listens on (plain HTTP)."
  type        = number
}

variable "hostname" {
  description = "Host name the ingress serves the app on."
  type        = string
}

variable "health_path" {
  description = "HTTP path used by the readiness and liveness probes."
  type        = string
}

variable "env" {
  description = "Non-secret environment variables."
  type        = map(string)
  default     = {}
}

variable "secret_keys" {
  description = "Secret environment variables the app needs. The values are set outside Terraform."
  type        = list(string)
  default     = []
}

variable "data_mount_path" {
  description = "Where the persistent disk is mounted."
  type        = string
}

variable "data_size" {
  description = "Size of the persistent disk."
  type        = string
  default     = "10Gi"
}

variable "data_volume_name" {
  description = "Name of a retained volume to reattach. Leave null for a new disk."
  type        = string
  default     = null
}

variable "storage_class" {
  description = "Storage class for the disk. It should retain disks after deletion."
  type        = string
  default     = "gatecrest-retain"
}

variable "run_as_uid" {
  description = "User and group ID the container runs as."
  type        = number
  default     = 1000
}

variable "ingress_namespace" {
  description = "Namespace of the ingress controller."
  type        = string
  default     = "traefik"
}

variable "ingress_class" {
  description = "Ingress class name."
  type        = string
  default     = "traefik"
}

variable "allowed_client_namespaces" {
  description = "Other app namespaces allowed to call this app inside the cluster."
  type        = list(string)
  default     = []
}

variable "resources" {
  description = "CPU and memory requests and limits."
  type = object({
    cpu_request    = string
    memory_request = string
    cpu_limit      = string
    memory_limit   = string
    # Scratch space. GKE Autopilot requires the request and limit to match.
    ephemeral_storage = optional(string, "1Gi")
  })
  default = {
    cpu_request    = "250m"
    memory_request = "512Mi"
    cpu_limit      = "1"
    memory_limit   = "1Gi"
  }
}
