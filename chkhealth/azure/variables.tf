variable "subscription_id" {
  description = "Azure subscription of the cluster."
  type        = string

  validation {
    condition     = var.subscription_id != "00000000-0000-0000-0000-000000000000"
    error_message = "Replace the example subscription_id in terraform.tfvars with yours: az account show --query id -o tsv"
  }
}

variable "resource_group_name" {
  description = "Resource group of the cluster."
  type        = string
  default     = "gatecrest"
}

variable "cluster_name" {
  description = "Name of the AKS cluster."
  type        = string
  default     = "gatecrest"
}

variable "image" {
  description = "Image pushed by scripts/build-push.sh."
  type        = string

  validation {
    condition     = !strcontains(var.image, "yourregistry") && !endswith(var.image, ":abc1234")
    error_message = "image is still the example value. Use the line printed by scripts/build-push.sh."
  }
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

variable "use_smtp_file" {
  description = "Mount smtp_config.json from the app's file secret, so scheduled reports can be emailed. Create it with scripts/set-secret-file.sh."
  type        = bool
  default     = false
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
