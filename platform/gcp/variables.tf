variable "project_id" {
  description = "GCP project to deploy into."
  type        = string

  validation {
    condition     = var.project_id != "your-gcp-project-id"
    error_message = "Replace the example project_id in terraform.tfvars with your GCP project ID."
  }
}

variable "region" {
  description = "Region for everything."
  type        = string
  default     = "us-central1"
}

variable "name" {
  description = "Prefix for resource names and the cluster name."
  type        = string
  default     = "gatecrest"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name must start with a letter, use lowercase letters, digits and hyphens, and be at most 20 characters."
  }
}

variable "authorized_cidrs" {
  description = "Address ranges allowed to reach the Kubernetes API, such as your own public IP as x.x.x.x/32."
  type        = list(string)

  validation {
    condition     = length(var.authorized_cidrs) > 0
    error_message = "authorized_cidrs needs at least one range, or nobody can manage the cluster."
  }

  validation {
    condition     = alltrue([for c in var.authorized_cidrs : can(cidrhost(c, 0)) && try(tonumber(split("/", c)[1]) >= 8, false)])
    error_message = "authorized_cidrs entries must be CIDRs of /8 or narrower; 0.0.0.0/0 is not allowed."
  }
}

variable "private_cluster_endpoint" {
  description = "Remove the public Kubernetes API address. Needs a working VPN or direct connection to manage the cluster."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Stop Terraform from deleting the cluster. Set to false and apply before destroying."
  type        = bool
  default     = true
}

variable "subnet_cidr" {
  description = "Range for nodes and the internal load balancer."
  type        = string
  default     = "10.60.0.0/20"
}

variable "pods_cidr" {
  description = "Range for pods. This is the source address your systems see over VPN."
  type        = string
  default     = "10.61.0.0/16"
}

variable "services_cidr" {
  description = "Range for Kubernetes services."
  type        = string
  default     = "10.62.0.0/20"
}

variable "control_plane_cidr" {
  description = "A /28 for the Kubernetes control plane."
  type        = string
  default     = "172.16.0.0/28"
}

variable "onprem_cidrs" {
  description = "Your own networks. The plan fails if they overlap the cloud ranges."
  type        = list(string)
  default     = []

  validation {
    condition     = !var.enable_vpn || length(var.onprem_cidrs) > 0
    error_message = "List your networks in onprem_cidrs when enable_vpn is true, so overlaps are caught."
  }
}

variable "enable_vpn" {
  description = "Create a site-to-site VPN to your firewall."
  type        = bool
  default     = false
}

variable "vpn_peer_ip" {
  description = "Public IPv4 address of your firewall."
  type        = string
  default     = null

  validation {
    condition     = !var.enable_vpn || var.vpn_peer_ip != null
    error_message = "Set vpn_peer_ip when enable_vpn is true."
  }
}

variable "vpn_peer_asn" {
  description = "BGP ASN of your firewall."
  type        = number
  default     = null

  validation {
    condition     = !var.enable_vpn || var.vpn_peer_asn != null
    error_message = "Set vpn_peer_asn when enable_vpn is true."
  }
}

variable "vpn_local_asn" {
  description = "Private BGP ASN for the cloud side."
  type        = number
  default     = 64514
}

variable "vpn_shared_secret" {
  description = "VPN pre-shared key, at least 20 characters. Pass it as TF_VAR_vpn_shared_secret."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = !var.enable_vpn || var.vpn_shared_secret != null
    error_message = "Set vpn_shared_secret when enable_vpn is true."
  }
}
