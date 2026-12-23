# AWS (EKS)

> **Not built yet.** There is no Terraform for this platform in the repository today, so there are
> no build steps to follow. This page says what is planned.

## Planned

| Part | Plan |
|---|---|
| Cluster | EKS with managed nodes in one availability zone |
| Network | VPC, NAT gateway with a fixed address, optional site-to-site VPN (Direct Connect if you have it) |
| Registry and disks | ECR and EBS |
| Entry point | Traefik behind an internal load balancer |
| Apps | chkHealth, 4tHealth, 4tHealth+, 4tLog, f5Health, 4tExecutive, 4tAnalyst |

## What you can use today

[`chkhealth/aws-ecs/`](../chkhealth/aws-ecs/README.md) runs chkHealth on ECS Fargate. It is not
Kubernetes, was carried over from the chkHealth repository, and has not been deployed from here.
It creates billed resources.

## Q&A

**Can I use the GCP guide on EKS?** No. The platform code is specific to GCP.

**When will this be ready?** There is no date. It follows testing of the GCP build.
