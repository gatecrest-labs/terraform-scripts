# Azure (AKS)

> **Not yet deployed by anyone.** The code passes formatting, validation, tests against mock
> providers, lint and a security scan. None of that proves it works in Azure. Please report what
> you find. It creates billed resources; see the [warning](../README.md#read-this-first).

This builds on **AKS**, the Azure Kubernetes Service.

## How it works

You clone this repository to your own computer and run everything from there.

| Step | What you do | Folder | How often |
|---|---|---|---|
| 1 | Build the network, cluster and image registry | `platform/azure` | Once |
| 2 | Connect your network with a VPN (optional for a first test) | `platform/azure` | Once |
| 3 | Build the entry point, the internal HTTPS front door for all apps | `platform/azure/ingress` | Once |
| 4 | Build the app's image, deploy it, point a host name at it | `chkhealth/azure` | Per app |

In each folder you copy `terraform.tfvars.example` to `terraform.tfvars`, edit it, and run
Terraform. Each folder keeps its own state, on your machine unless you copy `backend.tf.example`
to `backend.tf` before `init`. State contains sensitive values, including the VPN key.

**Just want to try it?** Do steps 1, 3 and 4 with demo mode, and
[test from your computer without a VPN](#testing-without-a-vpn).

## What gets created

| Folder | Creates |
|---|---|
| `platform/azure` | Resource groups `gatecrest` and `gatecrest-data`, virtual network, NAT gateway with a fixed address, AKS cluster with two `Standard_D2s_v5` nodes, container registry, managed identities, optional VPN gateway |
| `platform/azure/ingress` | Traefik behind an internal load balancer with a fixed address, and a disk class that keeps disks |
| `chkhealth/azure` | chkHealth: one pod, one managed disk, HTTPS through Traefik |

App disks are created in `gatecrest-data`, so removing the cluster does not delete them.

Billed items include the AKS nodes, the NAT gateway, public addresses, VPN gateway, load balancer,
managed disks and the registry. Use the
[Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) and set a budget alert.

## Before you start

- An Azure subscription where you are **Owner** (or Contributor plus User Access Administrator):
  the platform grants roles to the cluster.
- Quota for at least 6 vCPUs of the node size: two nodes, plus one during upgrades.
- Terraform 1.9+, the Azure CLI, `kubectl` and Docker.
- Your public IP address (`curl -s https://checkip.amazonaws.com`).

```bash
az login
az account show --query id -o tsv   # your subscription_id
```

Run every command below from the root of this repository.

## Step 1: build the platform

```bash
cp platform/azure/terraform.tfvars.example platform/azure/terraform.tfvars
# Edit it: subscription_id, location, authorized_cidrs (your IP/32), onprem_cidrs.
terraform -chdir=platform/azure init
terraform -chdir=platform/azure plan
terraform -chdir=platform/azure apply
terraform -chdir=platform/azure output
```

Keep the outputs; later steps use them. If you change `name`, set the matching
`resource_group_name`, `cluster_name` and `disk_resource_group_name` in the other folders. In a
region without availability zones, set `zones = []`.

## Step 2: connect your network

Skip this if you already have ExpressRoute or a VPN into this network.

Set these in `platform/azure/terraform.tfvars`, then apply again:

```hcl
enable_vpn      = true
vpn_peer_ip     = "198.51.100.10"   # your firewall's public address
vpn_peer_asn    = 65010             # your firewall's BGP ASN
vpn_peer_bgp_ip = "192.168.255.1"   # a private address on your firewall for BGP, not 169.254.x.x
```

```bash
export TF_VAR_vpn_shared_secret="$(openssl rand -base64 32)"
echo "$TF_VAR_vpn_shared_secret"   # enter this on your firewall
terraform -chdir=platform/azure apply
terraform -chdir=platform/azure output vpn_gateway_ip
terraform -chdir=platform/azure output vpn_bgp_address
```

A VPN gateway often takes 30 to 45 minutes to create. Keep the key somewhere safe: you need the
same value for every later apply. On your firewall, create an IKEv2 tunnel to `vpn_gateway_ip`,
and a BGP session from `vpn_peer_bgp_ip` to `vpn_bgp_address`. The Azure ASN is `65515` unless you
changed `vpn_local_asn`. There is one tunnel; the gateway is active-standby.

The gateway's zone-redundant public address needs a region with availability zones.

### Firewall rules on your side

| From | To | Port |
|---|---|---|
| Your users | `ingress_ip` | TCP 443 (and 80, which redirects) |
| `source_cidr` (default `10.70.0.0/20`) | Check Point MDS, SmartEvent and log servers | TCP 443 |
| `source_cidr` | RADIUS, TACACS+, LDAP, SNMP, SMTP, as you use them | the usual ports |

**Over VPN your systems see node addresses (`source_cidr`), not the NAT address.**
`nat_egress_ip` is only what internet services see.

## Step 3: build the entry point

```bash
$(terraform -chdir=platform/azure output -raw kubeconfig_command)
cp platform/azure/ingress/terraform.tfvars.example platform/azure/ingress/terraform.tfvars
# Edit it: subscription_id, and ingress_ip from the platform outputs.
terraform -chdir=platform/azure/ingress init
terraform -chdir=platform/azure/ingress apply
```

Load a certificate that covers your app names. Use one from your own CA, or for testing only:

```bash
scripts/make-test-cert.sh example.internal
scripts/set-tls.sh certs/tls.crt certs/tls.key
```

## Step 4: chkHealth

Start in demo mode. It uses built-in sample data and needs no Check Point server. chkHealth is the
only app built for this platform so far.

**1. Build and push the image.**

```bash
REGISTRY="$(terraform -chdir=platform/azure output -raw registry_url)"
az acr login --name "${REGISTRY%%.*}"
scripts/build-push.sh chkhealth main "$REGISTRY"
```

When it succeeds, the last line prints `Set image = "..."`. If it ends with an error, nothing was
uploaded.

**2. Deploy.**

```bash
cp chkhealth/azure/terraform.tfvars.example chkhealth/azure/terraform.tfvars
# Edit it: subscription_id and hostname, and replace the whole image line with the
# value build-push.sh printed. Leave demo_mode = true.
terraform -chdir=chkhealth/azure init
terraform -chdir=chkhealth/azure apply
kubectl get pods -n chkhealth --watch
```

**3. Add DNS.** Point your host name (for example `chkhealth.example.internal`) at `ingress_ip`.

**4. Sign in** at `https://your-host-name` as `demo-admin` with the password `gatecrest-demo`.
That password is published, so never put real data in demo mode.

### Testing without a VPN

The app has only an internal address. For a test, forward a port through the Kubernetes API. You
can skip step 2, the certificate in step 3 and the DNS record; you still need the rest of step 3,
which creates the disk class the app uses.

```bash
kubectl get pods -n chkhealth        # wait until the pod is Running and READY 1/1
kubectl port-forward -n chkhealth svc/chkhealth 8080:8080
```

Leave that running and open `http://localhost:8080`. If the sign-in page just reloads, your browser
is refusing the sign-in cookie over plain HTTP. Add `extra_env = { COOKIE_SECURE = "false" }` to
`chkhealth/azure/terraform.tfvars` and apply again, and remove it before using the normal HTTPS
address.

### Switching to your environment

In `chkhealth/azure/terraform.tfvars` set `demo_mode = false` and `mds_primary`, then:

```bash
terraform -chdir=chkhealth/azure apply
scripts/set-secrets.sh chkhealth chkhealth-secrets SECRET_KEY CP_API_KEY
kubectl rollout status -n chkhealth deploy/chkhealth
kubectl exec -it -n chkhealth deploy/chkhealth -- .venv/bin/python manage_users.py add admin --role admin
```

- `SECRET_KEY`: generate one with `openssl rand -hex 32`.
- `CP_API_KEY`: a read-only API key from your Check Point management server.
- Without `--role admin` a user is read-only.
- `set-secrets.sh` replaces the whole secret, so give every key each time.
- Use an IP address for `mds_primary` unless the cluster can resolve your internal names.

Other settings from chkHealth's `.env.example` go in `extra_env`, and secret ones in
`extra_secret_keys`.

**Scheduled email.** chkHealth reads its mail settings from a file, which holds a password, so it
goes in a secret. Copy `smtp_config.example.json` from the chkHealth repository as
`smtp_config.json`, fill it in, set `use_smtp_file = true`, apply, then:

```bash
scripts/set-secret-file.sh chkhealth chkhealth-files smtp_config.json
```

**Update chkHealth:** run `build-push.sh` again, set the new `image`, and apply.

## Removing things

Remove in this order: apps, then the entry point, then the platform.

```bash
terraform -chdir=chkhealth/azure destroy
terraform -chdir=platform/azure/ingress destroy
terraform -chdir=platform/azure destroy
```

The AKS cluster has no deletion protection here, so read the plan before you answer `yes`.
Removing the platform also deletes the images.

**App disks are kept** and keep billing:

```bash
az disk list --resource-group gatecrest-data --output table
az disk delete --resource-group gatecrest-data --name DISK_NAME
```

While disks remain, `destroy` of the platform stops with an error at the `gatecrest-data` resource
group. That is deliberate. Keep the group and its disks, or delete the disks and run `destroy`
again.

### Getting your data back

While the cluster still exists, after destroying an app:

```bash
kubectl get pv                          # find the Released volume; CLAIM shows which app it was
kubectl patch pv VOLUME_NAME -p '{"spec":{"claimRef":null}}'
```

Set `data_volume_name = "VOLUME_NAME"` in the app's `terraform.tfvars` and apply.

## Troubleshooting

**Terraform or `kubectl` times out reaching the cluster.**
Your public IP has probably changed. Update `authorized_cidrs` and apply `platform/azure`.

**`apply` fails with `AuthorizationFailed` on a role assignment.**
Your account cannot grant roles. See [Before you start](#before-you-start).

**`apply` fails saying a size or quota is not available.**
Change `node_vm_size` or `location`, or ask Azure for more quota.

**The plan says network ranges collide.**
One of your networks overlaps a cloud range. Change `vnet_cidr`, `pod_cidr` or `service_cidr`. The
entry point's `ingress_ip` changes with `vnet_cidr`.

**The pod shows `ImagePullBackOff`.**
The `image` value does not match what was pushed, or the push failed.

**The pod shows `CreateContainerConfigError`.**
The secret does not exist yet. Run `set-secrets.sh`; the pod starts by itself.

**The pod shows `CrashLoopBackOff`.**
Read why with `kubectl logs -n chkhealth deploy/chkhealth --previous`. A `SECRET_KEY` error means
the secret is missing that key.

**The pod restarts and `kubectl describe pod` shows `OOMKilled`.**
Set `resources` in `chkhealth/azure/terraform.tfvars` with more memory, and apply.

**The browser warns about the certificate.**
Expected with the test certificate. If you loaded your own, check it covers the host name.

**404 from Traefik.**
The browser's host name does not match `hostname` in the app's settings.

**The app loads but cannot reach the management server.**
Allow `source_cidr` on your firewall and in the server's trusted clients, and check the address is
routed over the VPN. For a private or self-signed certificate on the server, see chkHealth's
`CP_VERIFY_SSL` setting.

**The app cannot resolve internal host names.**
The cluster does not use your DNS servers. Use IP addresses. This repository does not set up DNS
forwarding.

**`Error handling -chdir option: ... no such file or directory`.**
You are inside one of the folders. These commands run from the top of the repository.

**The pod stays `Pending`.**
Run `kubectl describe pod -n chkhealth`. A volume permission message means the cluster identity
lacks access to `gatecrest-data`; role changes can take a few minutes to apply.

**The browser cannot connect.**
Check DNS returns `ingress_ip`, that you are on the VPN and that BGP is up. `kubectl get svc -n
traefik` should show `ingress_ip` as the external address.

**Can I use a private-only cluster API?**
Set `private_cluster_endpoint = true`. It rebuilds an existing cluster, and you then need a working
VPN or ExpressRoute, and private DNS resolution, to manage it. This path is untested.

**Is there anything to know about security?**
The cluster uses local admin certificates, which Terraform keeps in state for the entry point and
app folders: protect your state. Traefik can read Secrets across the cluster. Do not share this
cluster with workloads you do not trust.

## Q&A

**Where are the other apps?** Only chkHealth is built for AKS so far.
