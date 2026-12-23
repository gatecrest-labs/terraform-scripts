variable "name" {
  description = "Prefix for every resource name."
  type        = string
}

variable "region" {
  description = "Region for the subnet, router and addresses."
  type        = string
}

variable "subnet_cidr" {
  description = "Range for nodes and the internal load balancer."
  type        = string
}

variable "pods_cidr" {
  description = "Secondary range for pods."
  type        = string
}

variable "services_cidr" {
  description = "Secondary range for services."
  type        = string
}

variable "reserved_cidrs" {
  description = "Other ranges used on the cloud side, such as the GKE control plane."
  type        = list(string)
  default     = []
}

variable "onprem_cidrs" {
  description = "Your own networks. Used to reject ranges that overlap the ones above."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.onprem_cidrs : can(cidrhost(c, 0)) && can(regex("^[0-9.]+/[0-9]+$", c))])
    error_message = "Every entry in onprem_cidrs must be an IPv4 CIDR such as 10.0.0.0/16."
  }
}
