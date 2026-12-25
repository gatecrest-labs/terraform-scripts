output "region" {
  value       = var.region
  description = "Region."
}

output "cluster_name" {
  value       = aws_eks_cluster.this.name
  description = "EKS cluster name."
}

output "kubeconfig_command" {
  value       = "aws eks update-kubeconfig --name ${aws_eks_cluster.this.name} --region ${var.region}"
  description = "Run this to point kubectl at the cluster."
}

output "registry_url" {
  value       = "${split("/", values(aws_ecr_repository.app)[0].repository_url)[0]}/${var.name}"
  description = "Where to push app images."
}

output "nat_egress_ip" {
  value       = aws_eip.nat.public_ip
  description = "Source address seen by internet destinations."
}

output "source_cidr" {
  value       = local.node_subnet_cidr
  description = "Source range seen by your systems over VPN. Allow this on FortiManager, Check Point and BIG-IP."
}

output "ingress_ip" {
  value       = local.ingress_ip
  description = "Internal address to point app DNS records at, once platform/aws/ingress is applied."
}

output "vpn_tunnels" {
  description = "What to configure on your firewall, for each tunnel."
  value = var.enable_vpn ? [
    for t in [1, 2] : {
      aws_address      = t == 1 ? aws_vpn_connection.this[0].tunnel1_address : aws_vpn_connection.this[0].tunnel2_address
      aws_bgp_ip       = t == 1 ? aws_vpn_connection.this[0].tunnel1_vgw_inside_address : aws_vpn_connection.this[0].tunnel2_vgw_inside_address
      firewall_bgp_ip  = t == 1 ? aws_vpn_connection.this[0].tunnel1_cgw_inside_address : aws_vpn_connection.this[0].tunnel2_cgw_inside_address
      inside_tunnel_ip = t == 1 ? aws_vpn_connection.this[0].tunnel1_inside_cidr : aws_vpn_connection.this[0].tunnel2_inside_cidr
      aws_asn          = var.vpn_local_asn
    }
  ] : null
}
