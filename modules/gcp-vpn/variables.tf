variable "name" {
  description = "Prefix for every resource name."
  type        = string
}

variable "region" {
  description = "Region of the VPN gateway."
  type        = string
}

variable "network_id" {
  description = "VPC to connect."
  type        = string
}

variable "peer_ip" {
  description = "Public IPv4 address of your firewall."
  type        = string

  validation {
    condition     = can(cidrhost("${var.peer_ip}/32", 0))
    error_message = "peer_ip must be the IPv4 address of your firewall."
  }
}

variable "peer_asn" {
  description = "BGP ASN of your firewall."
  type        = number

  validation {
    condition     = var.peer_asn != var.local_asn
    error_message = "peer_asn and local_asn must be different."
  }
}

variable "local_asn" {
  description = "Private BGP ASN for the cloud side."
  type        = number

  validation {
    condition     = (var.local_asn >= 64512 && var.local_asn <= 65534) || (var.local_asn >= 4200000000 && var.local_asn <= 4294967294)
    error_message = "local_asn must be a private ASN (64512-65534 or 4200000000-4294967294)."
  }
}

variable "shared_secret" {
  description = "Pre-shared key, the same on both sides."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.shared_secret) >= 20
    error_message = "shared_secret must be at least 20 characters."
  }
}

variable "advertised_cidrs" {
  description = "Ranges announced to your firewall."
  type        = list(string)
}
