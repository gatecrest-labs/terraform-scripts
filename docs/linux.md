# Linux (k3s)

> **Not built yet.** There is no Terraform for this platform in the repository today, so there are
> no build steps to follow. This page says what is planned.

## Planned

| Part | Plan |
|---|---|
| Server | One you already have, RHEL or similar, reachable over SSH |
| Cluster | k3s, installed by Terraform |
| Images and disks | Images imported into k3s; data on the server's own disk |
| Entry point | The Traefik that ships with k3s |
| Apps | chkHealth, 4tHealth, 4tHealth+, 4tLog, f5Health, 4tExecutive, 4tAnalyst |

## Q&A

**Will Terraform create the server or VM?** No. You provide it.

**Do I need a VPN?** Only if users are not already on a network that can reach the server.

**When will this be ready?** There is no date. It follows testing of the GCP build.
