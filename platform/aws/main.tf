provider "aws" {
  region = var.region

  default_tags {
    tags = { project = var.name }
  }
}

locals {
  zones = coalesce(var.availability_zones, ["${var.region}a", "${var.region}b"])

  # Worker nodes and disks live in the first zone. The second exists because EKS requires two.
  node_subnet_cidr    = cidrsubnet(var.vpc_cidr, 3, 0)
  spare_subnet_cidr   = cidrsubnet(var.vpc_cidr, 3, 1)
  public_subnet_cidr  = cidrsubnet(var.vpc_cidr, 8, 64)
  ingress_subnet_cidr = cidrsubnet(var.vpc_cidr, 12, 1040)
  # Its own small subnet, so no node or pod can take this address first.
  ingress_ip = cidrhost(local.ingress_subnet_cidr, 10)

  # The same list scripts/build-push.sh reads.
  apps = [for line in split("\n", file("${path.module}/../../scripts/apps.env")) : split("=", line)[0] if can(regex("^[a-z0-9]", line))]
}

module "cidr_check" {
  source = "../../modules/cidr-overlap"

  cloud_cidrs  = [var.vpc_cidr, var.service_cidr]
  onprem_cidrs = var.onprem_cidrs
}

# ---- Network ----

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.name}-vpc" }

  lifecycle {
    precondition {
      condition     = length(module.cidr_check.overlaps) == 0
      error_message = "Network ranges collide: ${join("; ", module.cidr_check.overlaps)}."
    }
  }
}

resource "aws_subnet" "node" {
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.node_subnet_cidr
  availability_zone = local.zones[0]
  tags              = { Name = "${var.name}-nodes" }
}

resource "aws_subnet" "spare" {
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.spare_subnet_cidr
  availability_zone = local.zones[1]
  tags              = { Name = "${var.name}-spare" }
}

resource "aws_subnet" "ingress" {
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.ingress_subnet_cidr
  availability_zone = local.zones[0]
  # platform/aws/ingress finds this subnet by name.
  tags = { Name = "${var.name}-ingress" }
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.public_subnet_cidr
  availability_zone = local.zones[0]
  tags              = { Name = "${var.name}-public" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

# Outbound internet traffic always leaves from this address.
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.name}-nat-egress" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags          = { Name = var.name }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-public" }
}

resource "aws_route" "public_default" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-private" }
}

resource "aws_route" "private_default" {
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this.id
}

resource "aws_route_table_association" "private" {
  for_each = {
    node    = aws_subnet.node.id
    spare   = aws_subnet.spare.id
    ingress = aws_subnet.ingress.id
  }

  subnet_id      = each.value
  route_table_id = aws_route_table.private.id
}
