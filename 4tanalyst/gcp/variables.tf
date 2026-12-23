variable "project_id" {
  description = "GCP project of the cluster."
  type        = string

  validation {
    condition     = var.project_id != "your-gcp-project-id"
    error_message = "Replace the example project_id in terraform.tfvars with your GCP project ID."
  }
}

variable "region" {
  description = "Region of the cluster."
  type        = string
  default     = "us-central1"
}

variable "cluster_name" {
  description = "Name of the GKE cluster."
  type        = string
  default     = "gatecrest"
}

variable "image" {
  description = "Image pushed by scripts/build-push.sh."
  type        = string

  validation {
    condition     = !strcontains(var.image, "your-gcp-project-id") && !endswith(var.image, ":abc1234")
    error_message = "image is still the example value. Use the line printed by scripts/build-push.sh."
  }
}

variable "hostname" {
  description = "Name users type, such as 4tanalyst.example.internal."
  type        = string
}

variable "policy_db_file" {
  description = "Path to your policy_db.json, built as the app's README describes, or null. Must be under 1 MiB."
  type        = string
  default     = null
}

variable "zone_map_file" {
  description = "Path to your device_zone_map.yaml, or null."
  type        = string
  default     = null
}

variable "extra_env" {
  description = "Other non-secret settings from the app's .env.example."
  type        = map(string)
  default     = {}
}

variable "data_size" {
  description = "Size of the data disk."
  type        = string
  default     = "20Gi"
}

variable "data_volume_name" {
  description = "Retained volume to reattach after the app was destroyed."
  type        = string
  default     = null
}

variable "resources" {
  description = "CPU and memory for the app. Raise the memory if the pod is OOMKilled."
  type = object({
    cpu_request    = string
    memory_request = string
    cpu_limit      = string
    memory_limit   = string
  })
  default = {
    cpu_request    = "250m"
    memory_request = "2Gi"
    cpu_limit      = "1"
    memory_limit   = "4Gi"
  }
}
