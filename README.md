# Gatecrest Labs Terraform

Terraform for running the Gatecrest Labs apps in a container environment that is reachable only
over VPN or a direct connection.

> ## Read this first
>
> **This can cost you money.** Applying these files creates real cloud resources that are billed
> for as long as they exist, including a Kubernetes cluster and its nodes, NAT, VPN tunnels, disks and load
> balancers. Disks are **deliberately kept** after an app is removed, and keep billing until you
> delete them. Check your provider's pricing, set a budget alert, read every `terraform plan`, and
> tear down what you are not using. You are responsible for any charges.
>
> **This is a work in progress.** Test it in a non-production account before relying on it. It is
> provided as is, with no warranty (see [LICENSE](LICENSE)).
>
> **No affiliation.** This is an independent open-source project. It is not affiliated with,
> endorsed by, or supported by Fortinet, Inc., Check Point Software Technologies Ltd., or F5, Inc.
> FortiManager, FortiAnalyzer, FortiGate and Fortinet are trademarks of Fortinet, Inc. Check Point
> is a trademark of Check Point Software Technologies Ltd. F5 and BIG-IP are trademarks of F5, Inc.

## Status

| Platform | Platform build | Apps | Deployed by anyone? | Guide |
|---|---|---|---|---|
| GCP (GKE) | Partly tested | chkHealth, 4tHealth+, 4tLog, 4tExecutive; 4tHealth, f5Health and 4tAnalyst (not yet deployed) | chkHealth, 4tHealth+, 4tLog and 4tExecutive, by port-forward; no VPN | [docs/gcp.md](docs/gcp.md) |
| AWS (EKS) | Built, not yet deployed | chkHealth (not yet deployed) | Not yet deployed | [docs/aws.md](docs/aws.md) |
| Azure (AKS) | Built, not yet deployed | chkHealth (not yet deployed) | Not yet deployed | [docs/azure.md](docs/azure.md) |
| Linux (k3s) | Not built yet | none | Not yet deployed | [docs/linux.md](docs/linux.md) |

## How it fits together

```
your network --VPN or direct connection--> internal address --> Traefik --> app
                                                                 (cluster)
app --> your management servers (over the VPN) and the internet (from one fixed address)
```

You build each environment once, then add the apps you want.

```
platform/<cloud>/          network, VPN, cluster, image registry
platform/<cloud>/ingress/  the internal HTTPS entry point
<app>/<cloud>/             one app
modules/                   shared code the folders above use
scripts/                   build images, set secrets and certificates, run checks
docs/                      one guide per platform
```

`chkhealth/aws-ecs/` and `chkhealth/gcp-cloudrun/` are older, non-Kubernetes versions kept from
the chkHealth repository. Each has its own README.

## You will need

Terraform 1.9 or later, your cloud provider's command-line tool, `kubectl`, Docker, and a firewall
that supports IPsec with BGP (or an existing direct connection).

## Checks

`scripts/check.sh` formats, validates, tests, lints and security-scans everything. It needs
TFLint and Trivy, and no cloud credentials. See [CONTRIBUTING.md](CONTRIBUTING.md).

Passing these checks does **not** prove a deployment works. Only the status table says that.

On GitHub, the check workflow runs the same script, and the shared Gatecrest Labs security checks
(CodeQL, a gitleaks secret scan and dependency review) warn on every pull request. Dependabot
opens weekly grouped updates for Terraform providers, GitHub Actions and the 4tAnalyst image
against `development`. Changes are listed in [CHANGELOG.md](CHANGELOG.md).
