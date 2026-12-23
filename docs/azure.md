# Azure (AKS)

> **Not built yet.** There is no Terraform for this platform in the repository today, so there are
> no build steps to follow. This page says what is planned.

## Planned

| Part | Plan |
|---|---|
| Cluster | AKS (Azure Kubernetes Service) |
| Network | Virtual network, NAT gateway with a fixed address, optional VPN gateway (ExpressRoute if you have it) |
| Registry and disks | Azure Container Registry and Azure Disk |
| Entry point | Traefik behind an internal load balancer |
| Apps | chkHealth, 4tHealth, 4tHealth+, 4tLog, f5Health, 4tExecutive, 4tAnalyst |

## Q&A

**What is Azure's equivalent of EKS and GKE?** AKS, the Azure Kubernetes Service.

**When will this be ready?** There is no date. It follows testing of the GCP build.
