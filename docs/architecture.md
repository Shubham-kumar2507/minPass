# MiniPaaS — Architecture

## System Overview

MiniPaaS is a minimal Platform-as-a-Service that provides **ephemeral preview environments** for every pull request. It automates the entire lifecycle:

```
PR Opened → Docker Image Built → Isolated Namespace Created → Helm Deploys App → HTTPS URL Posted → PR Closed → Everything Cleaned Up
```

## Component Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        GitHub Actions                           │
│  PR Event → Build Image → Push ECR → Ansible → Post URL        │
└──────────────────────────────┬──────────────────────────────────┘
                               │
                     ┌─────────▼─────────┐
                     │   Amazon ECR       │
                     │ (Container Images) │
                     └─────────┬─────────┘
                               │
┌──────────────────────────────▼──────────────────────────────────┐
│                        EKS Cluster                              │
│                                                                 │
│  ┌─────────────────────────────────────────────────────────┐    │
│  │  System Node Group (on-demand, 2× t3.medium)           │    │
│  │  ┌──────────┐ ┌─────────────┐ ┌──────────┐ ┌────────┐ │    │
│  │  │ ingress- │ │ cert-manager│ │Prometheus│ │Kyverno │ │    │
│  │  │ nginx    │ │ + Let's     │ │+ Grafana │ │(policy)│ │    │
│  │  │ (NLB)    │ │ Encrypt     │ │          │ │        │ │    │
│  │  └──────────┘ └─────────────┘ └──────────┘ └────────┘ │    │
│  └─────────────────────────────────────────────────────────┘    │
│                                                                 │
│  ┌─────────────────────────────────────────────────────────┐    │
│  │  Preview Node Group (Spot, 0–5× t3.medium/t3.large)    │    │
│  │  ┌───────────────┐ ┌───────────────┐ ┌──────────────┐  │    │
│  │  │ app-pr-42     │ │ app-pr-99     │ │ app-pr-7     │  │    │
│  │  │ (namespace)   │ │ (namespace)   │ │ (namespace)  │  │    │
│  │  │ ┌───────────┐ │ │ ┌───────────┐ │ │ ┌──────────┐│  │    │
│  │  │ │Deployment │ │ │ │Deployment │ │ │ │Deployment ││  │    │
│  │  │ │Service    │ │ │ │Service    │ │ │ │Service    ││  │    │
│  │  │ │Ingress    │ │ │ │Ingress    │ │ │ │Ingress    ││  │    │
│  │  │ │HPA        │ │ │ │HPA        │ │ │ │HPA        ││  │    │
│  │  │ │NetPolicy  │ │ │ │NetPolicy  │ │ │ │NetPolicy  ││  │    │
│  │  │ └───────────┘ │ │ └───────────┘ │ │ └──────────┘│  │    │
│  │  └───────────────┘ └───────────────┘ └──────────────┘  │    │
│  └─────────────────────────────────────────────────────────┘    │
│                                                                 │
│  ┌─────────────────────────────────────────────────────────┐    │
│  │  Platform Namespace                                     │    │
│  │  ┌────────────────┐  ┌───────────────────────────┐      │    │
│  │  │ TTL Reaper     │  │ Cluster Autoscaler        │      │    │
│  │  │ (CronJob/15m)  │  │ (scale Spot 0↔5)          │      │    │
│  │  └────────────────┘  └───────────────────────────┘      │    │
│  └─────────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────────┘
                               │
                     ┌─────────▼─────────┐
                     │   Route 53        │
                     │ *.preview.domain  │
                     │ → NLB             │
                     └───────────────────┘
```

## Network Topology

- **VPC**: 10.0.0.0/16 with 2 public subnets across AZs
- **No NAT Gateway**: Cost savings — nodes in public subnets, locked down with security groups
- **Load Balancer**: AWS NLB created by ingress-nginx, internet-facing
- **DNS**: Single wildcard CNAME `*.preview.yourplatform.dev` → NLB
- **TLS**: One wildcard certificate from Let's Encrypt via cert-manager DNS-01

## Security Model

| Layer | Control | Purpose |
|-------|---------|---------|
| **Namespace Isolation** | Dedicated namespace per PR | Blast radius containment |
| **NetworkPolicies** | Default-deny + explicit allow | Previews can't talk to each other |
| **ResourceQuotas** | CPU/memory/pod limits per namespace | Prevent resource exhaustion |
| **LimitRange** | Default requests/limits | Every pod gets bounded resources |
| **Kyverno** | Pod security policies | Enforce non-root, resource limits, trusted registries |
| **RBAC** | Scoped roles per team | Least-privilege access |
| **OIDC** | GitHub Actions → AWS federation | No stored credentials |
| **Container Security** | Non-root, read-only rootfs, distroless | Minimal attack surface |

## Cost Model

| Resource | Hourly Cost (ap-south-1) | Monthly (8h/day, 22 days) | Notes |
|----------|-------------------------|--------------------------|-------|
| EKS Control Plane | ~$0.10/hr | ~$72 | Always on while cluster exists |
| System Nodes (2× t3.medium) | ~$0.084/hr | ~$15 | On-demand, always running |
| Preview Nodes (Spot t3.medium) | ~$0.013/hr | ~$2–5 | Scale to zero when idle |
| NLB | ~$0.027/hr | ~$5 | Plus data transfer |
| ECR | — | ~$1 | Storage only |
| Route 53 | — | ~$0.50 | Hosted zone + queries |
| **Total** | | **~$95–100/mo** | **Destroy nightly → ~$20/mo** |

> **Key savings**: Run `destroy_all.yml` when stopping for the day. EKS charges for the control plane even when idle. Spot instances for preview nodes save ~70% vs on-demand.

## Disaster Recovery

- **Infrastructure as Code**: All resources defined in Ansible playbooks — rebuilding from scratch takes ~15 minutes
- **Idempotent playbooks**: Re-running any playbook is safe and converges to desired state
- **ECR lifecycle**: Old images auto-expire after 7 days
- **TTL Reaper**: Orphaned namespaces auto-deleted within 15 minutes of expiry
- **State**: No persistent state beyond AWS resources — the Ansible playbooks ARE the source of truth

