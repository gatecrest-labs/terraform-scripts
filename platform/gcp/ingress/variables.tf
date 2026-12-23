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

variable "ingress_ip" {
  description = "The ingress_ip output of platform/gcp."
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
