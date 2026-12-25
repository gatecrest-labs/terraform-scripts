# AWS (EKS)

> **Not yet deployed by anyone.** The code passes formatting, validation, tests against mock
> providers, lint and a security scan. None of that proves it works in AWS. Please report what you
> find. It creates billed resources; see the [warning](../README.md#read-this-first).

This builds on **EKS**, Amazon's Kubernetes service.

## How it works

You clone this repository to your own computer and run everything from there.

| Step | What you do | Folder | How often |
|---|---|---|---|
| 1 | Build the network, cluster and image registry | `platform/aws` | Once |
| 2 | Connect your network with a VPN (optional for a first test) | `platform/aws` | Once |
| 3 | Build the entry point, the internal HTTPS front door for all apps | `platform/aws/ingress` | Once |
| 4 | Build the app's image, deploy it, point a host name at it | `chkhealth/aws` | Per app |

In each folder you copy `terraform.tfvars.example` to `terraform.tfvars`, edit it, and run
Terraform. Each folder keeps its own state, on your machine unless you copy `backend.tf.example`
to `backend.tf` before `init`. State contains sensitive values, including the VPN key.

**Just want to try it?** Do steps 1, 3 and 4 with demo mode, and
[test from your computer without a VPN](#testing-without-a-vpn).

## What gets created

| Folder | Creates |
|---|---|
| `platform/aws` | VPC, NAT gateway with a fixed address, EKS cluster with two private `t3.large` nodes, KMS key, API logs kept 30 days, an ECR repository per app, optional site-to-site VPN |
| `platform/aws/ingress` | Traefik behind an internal Network Load Balancer with a fixed address, and a disk class that keeps disks |
| `chkhealth/aws` | chkHealth: one pod, one EBS disk, HTTPS through Traefik |

Nodes and disks are in one availability zone. A second, empty subnet exists because EKS requires
two zones.

Billed items include the EKS cluster, the EC2 nodes, the NAT gateway and its address, the load
balancer, VPN connection, EBS disks, KMS, logs and image storage. Use the
[AWS pricing calculator](https://calculator.aws/) and set a budget alert.

## Before you start

- An AWS account where you can create networks, clusters and IAM roles (administrator on a test
  account is simplest).
- Terraform 1.9+, AWS CLI v2, `kubectl` and Docker.
- Your public IP address (`curl -s https://checkip.amazonaws.com`).

```bash
aws sts get-caller-identity   # confirms which account and identity you are using
```

Use the same identity for every step: the one that creates the cluster is its administrator.
Run every command below from the root of this repository.

## Step 1: build the platform

```bash
cp platform/aws/terraform.tfvars.example platform/aws/terraform.tfvars
# Edit it: region, authorized_cidrs (your IP/32), onprem_cidrs.
terraform -chdir=platform/aws init
terraform -chdir=platform/aws plan
terraform -chdir=platform/aws apply
terraform -chdir=platform/aws output
```

The cluster takes a while to create. Keep the outputs; later steps use them. If you change
`region` or `name`, set the same values (`region`, `cluster_name`) in the other folders.

## Step 2: connect your network

Skip this if you already have Direct Connect or a VPN into this VPC.

Set these in `platform/aws/terraform.tfvars`, then apply again:

```hcl
enable_vpn   = true
vpn_peer_ip  = "198.51.100.10"  # your firewall's public address
vpn_peer_asn = 65010            # your firewall's BGP ASN
```

```bash
export TF_VAR_vpn_shared_secret="k$(openssl rand -hex 24)"
echo "$TF_VAR_vpn_shared_secret"   # enter this on your firewall
terraform -chdir=platform/aws apply
terraform -chdir=platform/aws output vpn_tunnels
```

Keep the key somewhere safe: you need the same value for every later apply. On your firewall,
create **two** IKEv2 tunnels using the addresses in `vpn_tunnels`, with BGP on each. The AWS ASN is
`64512` unless you changed `vpn_local_asn`.

With your own Direct Connect or Transit Gateway, you must add the routes to the
`gatecrest-private` route table yourself.

### Firewall rules on your side

| From | To | Port |
|---|---|---|
| Your users | `ingress_ip` | TCP 443 (and 80, which redirects) |
| `source_cidr` (default `10.50.0.0/19`) | Check Point MDS, SmartEvent and log servers | TCP 443 |
| `source_cidr` | RADIUS, TACACS+, LDAP, SNMP, SMTP, as you use them | the usual ports |

**Over VPN your systems see node addresses (`source_cidr`), not the NAT address.**
`nat_egress_ip` is only what internet services see.

## Step 3: build the entry point

```bash
$(terraform -chdir=platform/aws output -raw kubeconfig_command)
cp platform/aws/ingress/terraform.tfvars.example platform/aws/ingress/terraform.tfvars
# Edit it: ingress_ip from the platform outputs, and client_cidrs (the networks your users are on).
terraform -chdir=platform/aws/ingress init
terraform -chdir=platform/aws/ingress apply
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
REGISTRY="$(terraform -chdir=platform/aws output -raw registry_url)"
aws ecr get-login-password --region us-east-1 |
  docker login --username AWS --password-stdin "${REGISTRY%%/*}"
scripts/build-push.sh chkhealth main "$REGISTRY"
```

When it succeeds, the last line prints `Set image = "..."`. If it ends with an error, nothing was
uploaded.

**2. Deploy.**

```bash
cp chkhealth/aws/terraform.tfvars.example chkhealth/aws/terraform.tfvars
# Edit it: hostname, and replace the whole image line with the
# value build-push.sh printed. Leave demo_mode = true.
terraform -chdir=chkhealth/aws init
terraform -chdir=chkhealth/aws apply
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
`chkhealth/aws/terraform.tfvars` and apply again, and remove it before using the normal HTTPS
address.

### Switching to your environment

In `chkhealth/aws/terraform.tfvars` set `demo_mode = false` and `mds_primary`, then:

```bash
terraform -chdir=chkhealth/aws apply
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

ECR tags cannot be overwritten. Pushing a commit you already pushed fails; the image is already
there, so use it.

## Removing things

Remove in this order: apps, then the entry point, then the platform.

```bash
terraform -chdir=chkhealth/aws destroy
terraform -chdir=platform/aws/ingress destroy
# Set deletion_protection = false in platform/aws/terraform.tfvars, then:
terraform -chdir=platform/aws apply
terraform -chdir=platform/aws destroy
```

Set `deletion_protection` back to `true` afterwards, so your next build is protected. Removing the
platform also deletes the images.

**App disks are kept** and keep billing. See what is left, and delete what you no longer want:

```bash
aws ec2 describe-volumes --filters Name=status,Values=available \
  --query 'Volumes[].[VolumeId,Size,CreateTime]' --output table
aws ec2 delete-volume --volume-id VOLUME_ID
```

That lists every unattached volume in the region, not only these; check before deleting. The KMS
key is deleted 30 days after the destroy.

### Getting your data back

While the cluster still exists, after destroying an app:

```bash
kubectl get pv                          # find the Released volume; CLAIM shows which app it was
kubectl patch pv VOLUME_NAME -p '{"spec":{"claimRef":null}}'
```

Set `data_volume_name = "VOLUME_NAME"` in the app's `terraform.tfvars` and apply.

## Troubleshooting

**Terraform or `kubectl` times out reaching the cluster.**
Your public IP has probably changed. Update `authorized_cidrs` and apply `platform/aws`.

**`kubectl` says you must be logged in.**
You are using a different AWS identity from the one that created the cluster.

**The plan says network ranges collide.**
One of your networks overlaps a cloud range. Change `vpc_cidr` or `service_cidr`. The entry point's
`ingress_ip` changes with `vpc_cidr`.

**The pod shows `ImagePullBackOff`.**
The `image` value does not match what was pushed, or the push failed.

**The pod shows `CreateContainerConfigError`.**
The secret does not exist yet. Run `set-secrets.sh`; the pod starts by itself.

**The pod shows `CrashLoopBackOff`.**
Read why with `kubectl logs -n chkhealth deploy/chkhealth --previous`. A `SECRET_KEY` error means
the secret is missing that key.

**The pod restarts and `kubectl describe pod` shows `OOMKilled`.**
Set `resources` in `chkhealth/aws/terraform.tfvars` with more memory, and apply.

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
Run `kubectl describe pod -n chkhealth`. A volume message means the `aws-ebs-csi-driver` add-on is
not healthy: check `kubectl get pods -n kube-system`.

**The browser cannot connect.**
Check DNS returns `ingress_ip`, that your address is inside `client_cidrs`, that a VPN tunnel is
up, and that the load balancer's targets are healthy (one healthy node is normal: only the node
running Traefik answers).

**Can I use a private-only cluster API?**
Set `private_cluster_endpoint = true` once the VPN works, and put your internal ranges in
`authorized_cidrs`. This path is untested.

**Is there anything to know about security?**
Traefik can read Secrets across the cluster so that it can serve certificates. Do not share this
cluster with workloads you do not trust.

## Q&A

**Can I use ECS instead of Kubernetes?** [`chkhealth/aws-ecs/`](../chkhealth/aws-ecs/README.md)
runs chkHealth on ECS Fargate. It was carried over from the chkHealth repository, has not been
deployed from here, and is separate from everything above.

**Where are the other apps?** Only chkHealth is built for EKS so far.
