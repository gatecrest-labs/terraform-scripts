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
  description = "Name users type, such as f5health.example.internal."
  type        = string
}

variable "demo_mode" {
  description = "Run on built-in sample data. Needs no BIG-IP or secrets. Never use it for real data."
  type        = bool
  default     = false
}

variable "devices_file" {
  description = "Path to your devices.json (the BIG-IPs to poll). Not needed in demo mode."
  type        = string
  default     = null

  validation {
    condition     = var.demo_mode || var.devices_file != null
    error_message = "Set devices_file, or set demo_mode = true."
  }
}

variable "advisories_file" {
  description = "Path to your advisories.yaml, or null."
  type        = string
  default     = null
}

variable "extra_env" {
  description = "Other non-secret settings from the app's .env.example."
  type        = map(string)
  default     = {}
}

variable "extra_secret_keys" {
  description = "Other secret settings, such as EXECUTIVE_API_TOKEN."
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
