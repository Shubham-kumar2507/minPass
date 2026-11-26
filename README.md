# MiniPaaS

**Minimal Platform-as-a-Service — Ephemeral Preview Environments for Every Pull Request**

One pipeline: PR opened → image built → isolated namespace created → Helm deploys the app → HTTPS URL posted on the PR → everything deleted on close, with a TTL reaper as a safety net.

```mermaid
flowchart LR
    A["PR Opened"] --> B["Build Image"]
    B --> C["Push to ECR"]
    C --> D["Create Namespace"]
    D --> E["Helm Deploy"]
    E --> F["Post HTTPS URL"]
    F --> G{"PR Closed?"}
    G -->|Yes| H["Delete Namespace"]
    G -->|No / Push| B
    H --> I["Comment: Cleaned up"]
```

## ✨ Features

- **Ephemeral Preview Environments** — Every PR gets its own isolated environment with a unique HTTPS URL
- **Full Isolation** — Dedicated namespace, NetworkPolicies, ResourceQuotas, and LimitRange per preview
- **Automated TLS** — Wildcard certificate via Let's Encrypt (one cert, unlimited previews)
- **Cost Optimized** — Spot instances, scale-to-zero, TTL reaper, and nightly teardown
- **Policy Enforcement** — Kyverno validates non-root containers, resource limits, and trusted registries
- **Multi-Tenant** — Team onboarding with namespaces, RBAC, and Grafana dashboards
- **Self-Healing** — HPA, Cluster Autoscaler, and idempotent Ansible playbooks
- **GitOps CI/CD** — GitHub Actions with OIDC federation (no stored credentials)

## 📁 Repository Structure

```
minipaas/
├── ansible/                        # Infrastructure automation
│   ├── requirements.yml            # Ansible Galaxy collections
│   ├── ansible.cfg                 # Ansible configuration
│   ├── inventory/hosts.yml         # Inventory (localhost)
│   ├── group_vars/all/
│   │   ├── vars.yml                # All configurable variables
│   │   └── vault.yml.example       # Secrets template
│   ├── playbooks/
│   │   ├── 01_foundation.yml       # VPC + ECR + EKS
│   │   ├── 02_platform.yml         # Add-ons (ingress, TLS, monitoring, Kyverno)
│   │   ├── create_preview.yml      # Create preview environment
│   │   ├── destroy_preview.yml     # Destroy single preview
│   │   ├── onboard_team.yml        # Onboard a new team
│   │   └── destroy_all.yml         # Tear down everything
│   └── roles/
│       ├── network/                # VPC, subnets, IGW, routes
│       ├── ecr/                    # ECR repository + lifecycle
│       ├── eks/                    # EKS cluster + node groups
│       ├── addons/                 # ingress, cert-manager, monitoring, Kyverno
│       ├── tenant/                 # Namespace isolation (quota, limits, netpol)
│       ├── preview_env/            # Helm deploy into preview namespace
│       └── cleanup/                # Reverse-order teardown
├── charts/preview-app/             # Generic Helm chart for every app
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/                  # Deployment, Service, Ingress, HPA
├── platform/                       # Kubernetes platform manifests
│   ├── reaper/                     # TTL CronJob (deletes expired previews)
│   ├── kyverno-policies/           # Pod security policies
│   └── rbac/                       # Cluster roles and bindings
├── sample-app/                     # Demo Go app + Dockerfile
├── scripts/                        # Local setup scripts
├── docs/                           # Architecture documentation
├── .github/workflows/
│   ├── preview.yml                 # PR preview CI/CD
│   └── destroy-all.yml             # Manual teardown
└── README.md
```

## 🚀 Quick Start

### Prerequisites

- AWS account with a budget alarm
- Domain in Route 53 (e.g., `yourplatform.dev`)
- Local tools: `aws`, `ansible`, `kubectl`, `helm`, `docker`, `kind`

```bash
# Install Ansible dependencies
pip install ansible boto3 botocore kubernetes
ansible-galaxy collection install -r ansible/requirements.yml
```

### Local Development (Free — kind cluster)

```bash
# Option 1: Automated setup
./scripts/local-setup.sh          # Linux/macOS
./scripts/local-setup.ps1         # Windows (PowerShell)

# Option 2: Manual
kind create cluster --name minipaas-local
helm install ingress-nginx ingress-nginx --repo https://kubernetes.github.io/ingress-nginx -n ingress-nginx --create-namespace
# ... see scripts/local-setup.sh for full steps

# Test
curl -H 'Host: myapp-pr-42.localtest.me' http://localhost
```

### AWS Deployment

```bash
# 1. Configure secrets
cp ansible/group_vars/all/vault.yml.example ansible/group_vars/all/vault.yml
# Edit vault.yml with your values, then:
ansible-vault encrypt ansible/group_vars/all/vault.yml

# 2. Provision foundation (VPC, ECR, EKS)
ansible-playbook ansible/playbooks/01_foundation.yml

# 3. Install platform services (ingress, TLS, monitoring, Kyverno)
ansible-playbook ansible/playbooks/02_platform.yml

# 4. Test a preview environment
ansible-playbook ansible/playbooks/create_preview.yml \
  -e pr_number=1 -e app=sample -e team=demo -e image_tag=latest

# 5. Onboard a team
ansible-playbook ansible/playbooks/onboard_team.yml -e team=backend

# 6. Tear down (saves money!)
ansible-playbook ansible/playbooks/destroy_all.yml -e confirm_destroy=yes
```

## ⚙️ Configuration

All variables are in [`ansible/group_vars/all/vars.yml`](ansible/group_vars/all/vars.yml):

| Variable | Default | Description |
|----------|---------|-------------|
| `aws_region` | `ap-south-1` | AWS region |
| `cluster_name` | `minipaas` | EKS cluster name |
| `vpc_cidr` | `10.0.0.0/16` | VPC CIDR block |
| `domain` | `yourplatform.dev` | Root domain |
| `preview_domain` | `preview.yourplatform.dev` | Preview subdomain |
| `kyverno_policy_mode` | `Audit` | `Audit` or `Enforce` |
| `preview_ttl_seconds` | `86400` | Preview TTL (24h) |

Secrets go in `vault.yml` (encrypted with `ansible-vault`).

## 🔄 CI/CD Flow

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub
    participant CI as GitHub Actions
    participant ECR as Amazon ECR
    participant EKS as EKS Cluster

    Dev->>GH: Open/Update PR
    GH->>CI: Trigger workflow
    CI->>CI: Build Docker image
    CI->>ECR: Push image
    CI->>EKS: ansible create_preview.yml
    EKS->>EKS: Create namespace + policies
    EKS->>EKS: Helm deploy app
    CI->>GH: Comment with HTTPS URL
    Dev->>Dev: Review preview

    Dev->>GH: Close/Merge PR
    GH->>CI: Trigger teardown
    CI->>EKS: ansible destroy_preview.yml
    EKS->>EKS: Delete namespace
    CI->>GH: Comment: cleaned up
```

## 💰 Cost Optimization

| Strategy | Savings | Implementation |
|----------|---------|----------------|
| **Spot Instances** | ~70% on preview nodes | Preview node group uses SPOT capacity |
| **Scale to Zero** | ~90% when idle | Cluster Autoscaler scales preview nodes 0↔5 |
| **TTL Reaper** | Prevents orphans | CronJob deletes expired namespaces every 15 min |
| **No NAT Gateway** | ~$32/mo saved | Public subnets + security groups |
| **Nightly Teardown** | ~$72/mo saved | `destroy_all.yml` removes EKS control plane |
| **Wildcard Cert** | Avoids rate limits | One cert for all previews vs per-PR certs |

**Estimated monthly cost**: ~\$95/mo (always-on) or ~\$20/mo (nightly teardown)

## 🔒 Security

- **Namespace isolation**: Each PR gets a dedicated namespace with NetworkPolicies
- **Default-deny networking**: Previews can't talk to each other
- **ResourceQuotas**: CPU/memory/pod limits prevent resource exhaustion
- **Kyverno policies**: Enforce non-root, resource limits, trusted registries
- **OIDC federation**: GitHub Actions uses AWS OIDC — no stored credentials
- **Non-root containers**: Distroless base images, read-only rootfs
- **Fork PR protection**: Fork PRs don't receive OIDC credentials

## 👥 Tenant Onboarding

```bash
ansible-playbook ansible/playbooks/onboard_team.yml -e team=payments
```

This creates:
- `payments-dev` and `payments-staging` namespaces with quotas
- RBAC Role + RoleBinding for the `payments-developers` group
- Grafana dashboard (auto-discovered by sidecar) with CPU, memory, and pod count panels

## 🗺️ What I'd Do Next

- **Karpenter**: Replace Cluster Autoscaler for faster, smarter node provisioning
- **Per-PR Databases**: Provision ephemeral RDS/DynamoDB per preview for stateful apps
- **ArgoCD/Tekton**: Replace GitHub Actions for in-cluster CI/CD
- **Preview Updates**: Edit existing PR comment instead of posting new ones
- **Chaos Mesh**: Scheduled PodChaos targeting preview namespaces to validate self-healing
- **Kubecost**: Per-team cost dashboard grouped by `platform/team` label
- **Multi-cluster**: Federate previews across regions for latency testing
- **Preview Databases**: Automated schema migrations with ephemeral databases

## 📄 License

[MIT](LICENSE)

