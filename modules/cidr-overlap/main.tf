# Finds your own ranges that collide with cloud ranges. No resources; the caller decides what to do.
terraform {
  required_version = ">= 1.9"
}

locals {
  # Each range as a first address and a size, as integers, so overlaps can be compared.
  ranges = {
    for cidr in distinct(concat(var.cloud_cidrs, var.onprem_cidrs)) :
    cidr => {
      start = sum([for i, octet in split(".", cidrhost(cidr, 0)) : tonumber(octet) * pow(256, 3 - i)])
      size  = pow(2, 32 - tonumber(split("/", cidr)[1]))
    }
  }
}
