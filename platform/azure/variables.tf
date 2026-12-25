variable "subscription_id" {
  description = "Azure subscription to deploy into."
  type        = string

  validation {
    condition     = var.subscription_id != "00000000-0000-0000-0000-000000000000"
    error_message = "Replace the example subscription_id in terraform.tfvars with yours: az account show --query id -o tsv"
  }
}

variable "location" {
  description = "Region for everything."
  type        = string
  default     = "eastus2"
}

variable "name" {
  description = "Prefix for resource names and the cluster name."
  type        = string
  default     = "gatecrest"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name)) && !endswith(var.name, "-")
    error_message = "name must start with a letter, use lowercase letters, digits and hyphens, not end with a hyphen, and be at most 20 characters."
  }
}

variable "authorized_cidrs" {
  description = "Address ranges allowed to reach the Kubernetes API, such as your own public IP as x.x.x.x/32. Not used by a private cluster."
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
  description = "Remove the public Kubernetes API address. Needs a working VPN or ExpressRoute to manage the cluster. Changing it rebuilds the cluster."
  type        = bool
  default     = false
}

variable "vnet_cidr" {
  description = "A /16 for the network."
  type        = string
  default     = "10.70.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_cidr, 0)) && endswith(var.vnet_cidr, "/16")
    error_message = "vnet_cidr must be a /16."
  }
}

variable "pod_cidr" {
  description = "Range for pods, used only inside the cluster."
  type        = string
  default     = "10.71.0.0/16"
}

variable "service_cidr" {
  description = "Range for Kubernetes services."
  type        = string
  default     = "10.72.0.0/20"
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

variable "node_vm_size" {
  description = "VM size of the worker nodes. Must be x86-64."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "node_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 2
}

variable "zones" {
  description = "Availability zones for the nodes. Use [] in a region without zones."
  type        = list(string)
  default     = ["1"]
}

variable "kubernetes_version" {
  description = "Kubernetes version. Null takes the current AKS default."
  type        = string
  default     = null
}

variable "enable_vpn" {
  description = "Create a site-to-site VPN to your firewall."
  type        = bool
  default     = false
}

variable "vpn_sku" {
  description = "Size of the VPN gateway."
  type        = string
  default     = "VpnGw1AZ"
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

variable "vpn_peer_bgp_ip" {
  description = "Private address your firewall uses for BGP, such as a loopback in onprem_cidrs."
  type        = string
  default     = null

  validation {
    condition     = !var.enable_vpn || var.vpn_peer_bgp_ip != null
    error_message = "Set vpn_peer_bgp_ip when enable_vpn is true."
  }

  # Azure needs extra gateway settings for these, which this repository does not make.
  validation {
    condition     = var.vpn_peer_bgp_ip == null || !startswith(coalesce(var.vpn_peer_bgp_ip, "-"), "169.254.")
    error_message = "vpn_peer_bgp_ip cannot be a 169.254.x.x address. Use a private address on your firewall."
  }
}

variable "vpn_local_asn" {
  description = "BGP ASN for the cloud side. 65515 is Azure's default."
  type        = number
  default     = 65515
}

variable "vpn_shared_secret" {
  description = "VPN pre-shared key, at least 20 characters. Pass it as TF_VAR_vpn_shared_secret."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = !var.enable_vpn || try(length(var.vpn_shared_secret) >= 20, false)
    error_message = "Set vpn_shared_secret, at least 20 characters, when enable_vpn is true."
  }
}
