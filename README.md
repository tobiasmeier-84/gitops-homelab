# gitops-homelab

A Kubernetes platform on a 3-node Proxmox home lab, defined almost entirely as code: hypervisor install, VM provisioning, OS configuration, cluster bootstrap and workload delivery all live in this repository, and it runs live services (see [Status](#status)).

This repo is a working reference for platform-engineering practice. Every non-trivial decision, including the ones where a real risk was knowingly accepted, is documented in [`docs/adr/`](docs/adr/). Decisions that are taken but not yet built are listed separately under [Planned](#planned-decided-not-implemented), so the tables below show what is actually in the repository.

## Guiding principle

If this repository and the credentials for the external providers it depends on (Cloudflare, backup storage and key providers) survived a total loss of the physical hardware, the entire platform should be reconstructable from git alone, hypervisor layer included.

This is the goal, with known exceptions today: the network devices (router and switches) are configured by hand ([ADR-0033](docs/adr/0033-network-device-config-out-of-iac-scope.md)), the age private key that decrypts the SOPS files lives outside the repository by design, and there is no CI pipeline yet.

## Stack overview

### Implemented

| Concern | What is in the repo | Where |
|---|---|---|
| Hypervisor | Proxmox VE on 3 physical nodes (`ceres`, `eros`, `pallas`), installed unattended from per-node answer files (ZFS RAID1 boot mirror). Storage pools, network bridges, ACME certificates and host settings are managed with OpenTofu | `proxmox-host/`, `opentofu/bootstrap-storage`, `proxmox-network`, `proxmox-acme`, `proxmox-host-config` |
| VM provisioning | OpenTofu with the `bpg/proxmox` provider and a reusable VM module. The prod environment defines 9 VMs (3 RKE2 nodes, 3 HAProxy, 1 ZTNA gateway, 2 DNS); the MinIO VM (`iapetus`) is provisioned separately. Remote state lives in self-hosted MinIO | `opentofu/modules/proxmox-vm`, `opentofu/environments/prod`, `opentofu/bootstrap-minio`, [ADR-0024](docs/adr/0024-self-hosted-opentofu-state-backend.md) |
| OS configuration | Ansible, 23 roles: base hardening (SSH password login off, chrony, QEMU guest agent, `unattended-upgrades`), RKE2, Longhorn, ArgoCD bootstrap, HAProxy/keepalived, CoreDNS, Pomerium, secret injection | `ansible/` |
| Kubernetes | RKE2, 3 server nodes with embedded etcd (combined control plane and worker), CIS profile with Pod Security Admission, Multus + Canal CNI | `ansible/roles/rke2`, [ADR-0001](docs/adr/0001-why-rke2-over-k3s.md), [0013](docs/adr/0013-canal-over-cilium.md), [0041](docs/adr/0041-rke2-cis-hardening.md) |
| Storage | Longhorn, installed by Ansible as an RKE2 HelmChart, on a dedicated NVMe disk per node, replication over a dedicated STORAGE VLAN (Multus). StorageClasses with 3 replicas, plus a single-replica class for disposable data | `ansible/roles/longhorn`, `longhorn-disk` |
| GitOps delivery | ArgoCD, installed by Ansible, then a root Application (app-of-apps) over `gitops/apps/` with automated prune and self-heal. 15 Applications | `gitops/`, `ansible/roles/argocd`, [ADR-0003](docs/adr/0003-argocd-app-of-apps.md), [0046](docs/adr/0046-app-of-apps-directory-pattern.md) |
| Secrets | SOPS + age: encrypted files in the repo, decrypted on the operator's workstation and injected by Ansible roles as Kubernetes Secrets (and into OpenTofu runs). There is no in-cluster decryption | `.sops.yaml`, `ansible/secrets/`, `ansible/roles/*-secret*`, [ADR-0004](docs/adr/0004-sops-age-secrets.md) |
| Ingress and load balancing | The Traefik that ships with RKE2 (ServiceLB), behind 3 HAProxy VMs with a keepalived (VRRP) virtual IP: SNI-based TCP routing with PROXY protocol | `ansible/roles/haproxy`, `ansible/roles/rke2`, [ADR-0040](docs/adr/0040-rke2-traefik-servicelb.md) |
| DNS and certificates | Cloudflare DNS records in OpenTofu; cert-manager with DNS-01 via Cloudflare (ClusterIssuer from Ansible); DDNS updater CronJob (`pella`, every 5 minutes); internal CoreDNS on 2 VMs; Let's Encrypt certificates on the Proxmox hosts | `opentofu/cloudflare`, `gitops/apps/cert-manager`, `gitops/manifests/pella`, `ansible/roles/coredns`, [ADR-0007](docs/adr/0007-dns-certs-cloudflare.md) |
| Identity / SSO | Microsoft Entra ID: app registrations, groups and app roles defined in OpenTofu; assignment required on every service principal. Native OIDC for Proxmox, ArgoCD, Grafana and Nextcloud | `opentofu/entraid`, `opentofu/proxmox-entraid`, `ansible/roles/argocd-oidc`, [ADR-0018](docs/adr/0018-entraid-sso-integration-scope.md), [0050](docs/adr/0050-entra-id-app-role-assignment-required.md) |
| Authorization | Captain / Crew / Passenger tiers from Entra app roles, mapped to Proxmox ACLs (OpenTofu), ArgoCD RBAC and Grafana roles | [ADR-0042](docs/adr/0042-cross-service-rbac.md) |
| Admin-plane access (ZTNA) | Pomerium on its own VM (`deimos`), authenticating against Entra ID: HTTPS access to the Proxmox UI, Grafana and Plex, and SSH proxying to Proxmox hosts, cluster VMs and network devices (Proxmox hosts and VMs trust a Pomerium SSH CA). Used for services without native SSO instead of oauth2-proxy | `ansible/roles/pomerium`, `ansible/roles/proxmox-ssh-ca`, [ADR-0045](docs/adr/0045-ztna-architecture.md), [0047](docs/adr/0047-ztna-pomerium-deployment.md) |
| Monitoring | kube-prometheus-stack (Prometheus, Alertmanager, Grafana with Entra login), Proxmox exporters (node-exporter, pve-exporter), network monitoring (ICMP and SNMPv3), dashboards as code for cluster, ArgoCD and backups, Longhorn, Proxmox and network. E-mail alerts only for urgent conditions | `gitops/apps/monitoring`, `gitops/apps/monitoring-config`, `gitops/manifests/monitoring`, [ADR-0056](docs/adr/0056-monitoring-concept.md) |
| Backups | Dual-chain, cross-provider, per-run-encrypted backups of PVs: snapshot, compress, encrypt with a per-run age key, upload to two independent providers (OVHcloud and Backblaze B2) with the keys held in Azure Key Vault and Bitwarden Secrets Manager. Two Helm charts (Nextcloud; per-app with a hard maximum backup age). A restore drill was done once by hand (2026-11-03) | `gitops/charts/backup-cronjob`, `gitops/charts/app-backup`, `opentofu/backup-infra-*`, [ADR-0005](docs/adr/0005-backup-design.md), [0054](docs/adr/0054-per-app-backup-with-hard-maximum-age.md) |
| Network segmentation | 6 VLANs (HOME untagged, MGMT, CLUSTER, STORAGE, DMZ-INGRESS, EGRESS). The Proxmox bridges and VM NICs are in OpenTofu; the Cisco RV320 and the two HPE 5130 switches are configured by hand | `opentofu/proxmox-network`, [ADR-0031](docs/adr/0031-vlan-network-segmentation.md), [0033](docs/adr/0033-network-device-config-out-of-iac-scope.md) |
| Naming convention | Belt objects (Proxmox hosts), stations (network devices), moons (VMs, by tier: Saturn for cluster and MinIO, Neptune for HAProxy, Mars for ZTNA, Uranus for DNS), ships (workloads) | [ADR-0035](docs/adr/0035-naming-convention.md), [0044](docs/adr/0044-uranus-special-infra-naming.md) |

### Planned (decided, not implemented)

An ADR marked "Accepted" records a decision, not necessarily its implementation. These decisions have an ADR but no code in the repository yet. Deferred work is tracked in [`docs/BACKLOG.md`](docs/BACKLOG.md).

| Item | Decision | State today |
|---|---|---|
| Container registry cache | Harbor, pull-through cache and vulnerability scanning ([ADR-0017](docs/adr/0017-harbor-over-plain-registry-mirror.md)) | Not deployed; images are pulled directly from the upstream registries |
| Kubernetes API SSO and RBAC | Entra ID login via kubelogin, groups mapped to Kubernetes RBAC and Harbor roles ([ADR-0018](docs/adr/0018-entraid-sso-integration-scope.md), [0021](docs/adr/0021-entraid-group-authorization-mapping.md)) | Not configured; native OIDC exists only for Proxmox, ArgoCD, Grafana and Nextcloud |
| oauth2-proxy | In front of services without native OIDC ([ADR-0019](docs/adr/0019-oauth2-proxy-for-unauthenticated-services.md)) | Not deployed; Pomerium covers admin-plane access. The Longhorn, Prometheus and Alertmanager UIs are not exposed through any ingress or Pomerium route |
| OS reboot orchestration | Kured ([ADR-0015](docs/adr/0015-kured-over-unattended-upgrades-alone.md)) | Not deployed; security updates come from `unattended-upgrades`, reboots are manual (see the node-maintenance runbook) |
| Perimeter protection | CrowdSec in front of HAProxy ([ADR-0014](docs/adr/0014-crowdsec-over-fail2ban.md)) | Not deployed; the Cisco RV320 is the perimeter ([ADR-0032](docs/adr/0032-rv320-eol-risk-accepted.md)) |
| Router replacement | MikroTik RB5009 replaces the RV320 ([ADR-0051](docs/adr/0051-mikrotik-router-replacement.md)) | Configuration written and tested in isolation (`opentofu/medina`); not in service, WAN not connected |
| Image provenance | cosign signing, enforced by an admission controller ([ADR-0030](docs/adr/0030-image-signing-admission-control.md)) | Not implemented (Pod Security Admission is active, but there is no image policy) |
| Dependency freshness | Renovate for Helm chart and image updates ([ADR-0027](docs/adr/0027-renovate-dependency-updates.md)) | Not configured; versions are set by hand in the manifests |
| Log aggregation | Loki, plus syslog from network devices ([ADR-0016](docs/adr/0016-kube-prometheus-stack-over-victoriametrics.md), [ADR-0056](docs/adr/0056-monitoring-concept.md) stage 5) | Not deployed |
| External availability check | Dead-man's-switch heartbeat and push notifications ([ADR-0028](docs/adr/0028-external-dead-mans-switch.md), ADR-0056 stages 3 and 4) | Not built; the only outside check is an e-mail ping from the router |
| CI pipeline | Self-hosted runner for OpenTofu and Ansible changes ([ADR-0048](docs/adr/0048-iac-pipeline-architecture.md), proposed) | Not built; no workflow exists, see [`.github/workflows/`](.github/workflows/) |
| Repository mirror | Mirror to a second, self-hosted remote ([decision log](docs/architecture-decisions.md)) | Not set up |
| Automated restore drills | Scheduled restore tests of the backups ([decision log](docs/architecture-decisions.md)) | Manual drill done once; automation is in the backlog |

See [`docs/architecture-decisions.md`](docs/architecture-decisions.md) for the decision log and [`docs/adr/`](docs/adr/) for the individual ADRs.

## Repository layout

```
.
├── ansible/
│   ├── site.yml                    # playbook entry point, roles per host group
│   ├── inventory.ini, inventory/   # hosts: rke2_nodes, haproxy, dns, belt (Proxmox), deimos, ...
│   ├── group_vars/
│   ├── secrets/                    # SOPS-encrypted credentials used by the *-secret(s) roles
│   └── roles/                      # 23 roles: common, rke2, longhorn, longhorn-disk, argocd,
│                                   #   argocd-oidc, cert-manager-issuer, haproxy, coredns, pomerium,
│                                   #   proxmox-ssh-ca, proxmox-monitoring, monitoring-secrets, ...
├── opentofu/
│   ├── modules/proxmox-vm/         # reusable VM module (bpg/proxmox)
│   ├── environments/prod/          # the 9 VMs: 3 RKE2 nodes, 3 HAProxy, ZTNA gateway, 2 DNS
│   ├── bootstrap-minio/            # MinIO VM (iapetus), the remote state backend (ADR-0024)
│   ├── bootstrap-storage/          # Proxmox storage pools
│   ├── proxmox-network/            # Proxmox bridges for the VLANs
│   ├── proxmox-acme/               # Let's Encrypt certificates on the Proxmox hosts
│   ├── proxmox-host-config/        # general Proxmox host settings
│   ├── proxmox-entraid/            # Proxmox OIDC realm, groups and ACLs
│   ├── entraid/                    # Entra ID app registrations, groups, app roles
│   ├── cloudflare/                 # DNS records
│   ├── backup-infra-*/             # storage and key vaults of the two backup chains
│   ├── backblaze/                  # B2 bucket for the state backup
│   └── medina/                     # MikroTik router config (tested in isolation, not in service)
├── proxmox-host/                   # answer-file template, node values and renderer for the automated Proxmox install
├── gitops/
│   ├── bootstrap/root-app.yaml     # root Application (app-of-apps), applied by Ansible
│   ├── apps/                       # one folder per ArgoCD Application (15 application.yaml;
│   │                               #   a few folders hold only a placeholder README)
│   ├── charts/                     # own Helm charts: backup-cronjob, app-backup
│   └── manifests/                  # plain manifests the Applications point at (apps/ vs manifests/: ADR-0046)
├── backup/image/                   # README only; the backup scripts run from ConfigMaps in gitops/charts/
├── scripts/                        # helper scripts (app-backup-creds.sh)
├── docs/
│   ├── architecture-decisions.md   # decision log
│   ├── adr/                        # 56 ADRs, one file per significant decision
│   ├── runbooks/                   # 5 runbooks (node maintenance, Proxmox reinstall, app backup restore, ...)
│   ├── research/                   # ZTNA tool comparison (Pomerium vs Pangolin)
│   └── BACKLOG.md                  # deliberately deferred work
├── .github/workflows/              # README only: CI is planned (ADR-0048), no workflow exists yet
├── .pre-commit-config.yaml         # local hooks (detect-secrets, tofu fmt/validate, ansible-lint)
├── .sops.yaml                      # SOPS rules (age)
├── CLAUDE.md                       # working rules for AI-assisted changes
└── LICENSE
```

## Status

The platform is built and runs live workloads. Three physical Proxmox hosts carry 10 VMs provisioned from OpenTofu (3 RKE2 nodes, 3 HAProxy, a ZTNA gateway, 2 DNS, a MinIO state backend). The RKE2 node VMs have been destroyed and re-provisioned from code to prove the rebuild path ([ADR-0041](docs/adr/0041-rke2-cis-hardening.md)). ArgoCD manages 15 Applications:

- Nextcloud (`rocinante`) with PostgreSQL through CloudNativePG (`barbapiccola`), Redis (`serrio-mal`), Collabora Online (`guanshiyin`) and dual-chain backups
- Plex (`behemoth`)
- the DDNS updater (`pella`)
- an application from a separate repository (`forscher-app`) with per-app backups
- platform services: cert-manager, the CloudNativePG operator and the monitoring stack

The repository holds 56 ADRs and 5 runbooks. Several ADRs describe decisions that are not implemented yet; they are listed under [Planned](#planned-decided-not-implemented). The largest gaps are the missing CI pipeline, log aggregation, an external availability check, and an EOL router at the perimeter.

## License

MIT, see [`LICENSE`](LICENSE).