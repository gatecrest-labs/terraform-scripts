variable "project_id" {
  description = "GCP project of the cluster."
  type        = string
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
}

variable "hostname" {
  description = "Name users type, such as chkhealth.example.internal."
  type        = string
}

variable "demo_mode" {
  description = "Run on built-in sample data. Needs no Check Point server or secrets. Never use it for real data: the sign-in is published."
  type        = bool
  default     = false
}

variable "mds_primary" {
  description = "Host name or IP of your primary Provider-1 MDS."
  type        = string
  default     = null

  validation {
    condition     = var.demo_mode || (var.mds_primary != null && var.mds_primary != "")
    error_message = "Set mds_primary, or set demo_mode = true."
  }
}

variable "extra_env" {
  description = "Other non-secret settings from chkHealth's .env.example, such as CP_MDS_3 or RADIUS_ENABLED."
  type        = map(string)
  default     = {}
}

variable "extra_secret_keys" {
  description = "Other secret settings, such as RADIUS_SECRET or TACACS_SECRET."
  type        = list(string)
  default     = []
}

variable "data_size" {
  description = "Size of the data disk."
  type        = string
  default     = "10Gi"
}

variable "data_volume_name" {
  description = "Retained volume to reattach after the app was destroyed."
  type        = string
  default     = null
}

variable "allowed_client_namespaces" {
  description = "Other apps allowed to call chkHealth inside the cluster."
  type        = list(string)
  default     = ["4texecutive"]
}
