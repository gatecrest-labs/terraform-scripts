variable "region" {
  description = "Region for everything."
  type        = string
  default     = "us-east-1"
}

variable "availability_zones" {
  description = "Two zones in the region. Nodes and disks use the first. Default: the region's a and b."
  type        = list(string)
  default     = null

  validation {
    condition     = var.availability_zones == null || try(length(distinct(var.availability_zones)) == 2, false)
    error_message = "availability_zones needs exactly two different zones."
  }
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

variable "vpc_cidr" {
  description = "A /16 for the network: nodes, pods and the entry point."
  type        = string
  default     = "10.50.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a /16."
  }
}

variable "service_cidr" {
  description = "Range for Kubernetes services."
  type        = string
  default     = "10.51.0.0/20"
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

variable "node_instance_type" {
  description = "EC2 instance type of the worker nodes. Must be x86-64."
  type        = string
  default     = "t3.large"
}

variable "node_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2
}

variable "kubernetes_version" {
  description = "Kubernetes version. Null takes the current EKS default."
  type        = string
  default     = null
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
  default     = 64512
}

variable "vpn_shared_secret" {
  description = "VPN pre-shared key: 20 to 64 letters, digits, periods or underscores, not starting with 0. Pass it as TF_VAR_vpn_shared_secret."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = !var.enable_vpn || can(regex("^[A-Za-z1-9._][A-Za-z0-9._]{19,63}$", var.vpn_shared_secret))
    error_message = "Set vpn_shared_secret: 20 to 64 letters, digits, periods or underscores, not starting with 0."
  }
}
