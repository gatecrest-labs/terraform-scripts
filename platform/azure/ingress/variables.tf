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

variable "disk_resource_group_name" {
  description = "The disk_resource_group_name output of platform/azure."
  type        = string
  default     = "gatecrest-data"
}

variable "cluster_name" {
  description = "Name of the AKS cluster."
  type        = string
  default     = "gatecrest"
}

variable "ingress_ip" {
  description = "The ingress_ip output of platform/azure."
  type        = string

  validation {
    condition     = can(regex("^(10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)", var.ingress_ip))
    error_message = "ingress_ip must be a private address; the entry point is never public."
  }
}

variable "tls_secret_name" {
  description = "TLS secret holding your certificate, created by scripts/set-tls.sh."
  type        = string
  default     = "gatecrest-tls"
}

variable "chart_version" {
  description = "Traefik Helm chart version."
  type        = string
  default     = "43.3.1"
}
