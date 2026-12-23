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
  description = "Name users type, such as 4thealth.example.internal."
  type        = string
}

variable "fmg_host" {
  description = "Host name or IP of your primary FortiManager."
  type        = string

  validation {
    condition     = var.fmg_host != ""
    error_message = "Set fmg_host."
  }
}

variable "use_infra_targets_file" {
  description = "Mount infra_targets.json from the app's file secret, created with scripts/set-secret-file.sh."
  type        = bool
  default     = false
}

variable "naming_file" {
  description = "Path to your naming.yaml, or null."
  type        = string
  default     = null
}

variable "review_requirements_file" {
  description = "Path to your review_requirements.yaml, or null."
  type        = string
  default     = null
}

variable "protocol_severity_file" {
  description = "Path to your protocol_severity.json, or null."
  type        = string
  default     = null
}

variable "extra_env" {
  description = "Other non-secret settings from the app's .env.example."
  type        = map(string)
  default     = {}
}

variable "extra_secret_keys" {
  description = "Other secret settings, such as ANTHROPIC_API_KEY or RADIUS_SECRET."
  type        = list(string)
  default     = []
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
    memory_request = "512Mi"
    cpu_limit      = "1"
    memory_limit   = "1Gi"
  }
}
