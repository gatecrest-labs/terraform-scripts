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
  description = "HTTP path used by the readiness and liveness probes. Ignored for tcp probes."
  type        = string
  default     = "/"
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

variable "command" {
  description = "Replaces the image's start command. Leave empty to keep it."
  type        = list(string)
  default     = []
}

variable "extra_containers" {
  description = "Other processes in the same pod, by name. They share the image, settings and files; env adds or overrides settings."
  type = map(object({
    command = list(string)
    env     = optional(map(string), {})
  }))
  default = {}
}

variable "file_mounts" {
  description = "Files the app writes, as full path => starting content. Each is kept on the data disk."
  type        = map(string)
  default     = {}

  validation {
    condition     = length(distinct([for p in keys(var.file_mounts) : basename(p)])) == length(var.file_mounts)
    error_message = "file_mounts needs a different file name for every path."
  }
}

variable "config_files" {
  description = "Read-only settings files, as full path => content. Not for secrets."
  type        = map(string)
  default     = {}

  validation {
    condition     = length(distinct([for p in keys(var.config_files) : basename(p)])) == length(var.config_files)
    error_message = "config_files needs a different file name for every path."
  }
}

variable "secret_files" {
  description = "Read-only secret files, as full path => key in the <name>-files secret, created outside Terraform."
  type        = map(string)
  default     = {}
}

variable "host_aliases" {
  description = "Extra host names inside the pod, as IP address => names."
  type        = map(list(string))
  default     = {}
}

variable "probe_type" {
  description = "How to check the app is up: http or tcp."
  type        = string
  default     = "http"

  validation {
    condition     = contains(["http", "tcp"], var.probe_type)
    error_message = "probe_type must be http or tcp."
  }
}

variable "linked_files" {
  description = "SQLite databases the app writes, as full paths. They are linked onto the data disk at start. Needs command."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.linked_files) + length(var.linked_dirs) == 0 || length(var.command) > 0
    error_message = "linked_files and linked_dirs need command, because the start command is wrapped."
  }
}

variable "linked_dirs" {
  description = "Folders the app writes, as full paths, linked onto the data disk at start. Needs command."
  type        = list(string)
  default     = []
}
