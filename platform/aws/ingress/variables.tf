variable "region" {
  description = "Region of the cluster."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the EKS cluster: the name used in platform/aws."
  type        = string
  default     = "gatecrest"
}

variable "ingress_ip" {
  description = "The ingress_ip output of platform/aws."
  type        = string

  validation {
    condition     = can(regex("^(10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)", var.ingress_ip))
    error_message = "ingress_ip must be a private address; the entry point is never public."
  }
}

variable "client_cidrs" {
  description = "Your networks that may open the apps, such as your office ranges."
  type        = list(string)

  validation {
    condition     = length(var.client_cidrs) > 0 && alltrue([for c in var.client_cidrs : can(cidrhost(c, 0)) && try(tonumber(split("/", c)[1]) >= 8, false)])
    error_message = "client_cidrs needs at least one CIDR of /8 or narrower; 0.0.0.0/0 is not allowed."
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
