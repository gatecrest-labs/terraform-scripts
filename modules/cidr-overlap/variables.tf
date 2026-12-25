variable "cloud_cidrs" {
  description = "Ranges used on the cloud side."
  type        = list(string)
}

variable "onprem_cidrs" {
  description = "Your own networks."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.onprem_cidrs : can(cidrhost(c, 0)) && can(regex("^[0-9.]+/[0-9]+$", c))])
    error_message = "Every entry in onprem_cidrs must be an IPv4 CIDR such as 10.0.0.0/16."
  }
}
