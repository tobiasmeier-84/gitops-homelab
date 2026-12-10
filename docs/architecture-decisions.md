# Architecture Decisions — Full Decision Log

This document is the consolidated summary of the design decisions behind this home-lab platform. It exists so that every non-obvious choice — including the ones where a real risk was knowingly accepted — is explained, not just implemented. Individual decisions with significant reasoning are broken out as standalone ADRs in [`docs/adr/`](adr/); this file is the overview.

**A decision is not the same as an implementation.** An ADR marked "Accepted" records that a decision was taken, not that it has been built. The *Status* column below says what is actually in the repository. The README lists the unbuilt items under [Planned](../README.md#planned-decided-not-implemented); deferred work is tracked in [`BACKLOG.md`](BACKLOG.md).

## Scope

The platform: a 3-node Proxmox cluster running an RKE2 Kubernetes cluster (for Nextcloud and similar workloads), defined as code (OpenTofu, Ansible, GitOps manifests) in a public git repository, with encrypted secrets, cross-provider backups and a monitoring stack.

The governing principle across every decision in this document: **if this repository and the credentials for the external providers it depends on survived a total loss of the physical hardware, the entire platform — hypervisor layer included — should be reconstructable from git alone.**

This is the goal, not a fully verified property. Known exceptions today: network devices (router and switches) are configured by hand (ADR-0033), the age private key lives outside the repository by design, a full end-to-end disaster-recovery exercise has not been run (ADR-0023), and there is no CI pipeline yet (ADR-0048).

## Status legend

| Status | Meaning |
|---|---|
| **Implemented** | Present in the repository as code or configuration |
| **Partial** | Part of the decision is built; the note says what is missing or different |
| **Planned** | Decided (ADR or log entry), but no implementation in the repository yet |
| **Accepted risk** | A known risk was knowingly accepted; nothing to build |

## Decision log

| Layer | Item | Decision | Status | ADR |
|---|---|---|---|---|
| Hardware | Power protection | Include — UPS (Eaton); automated graceful shutdown (NUT) backlogged | **Partial** — UPS is in place; NUT shutdown is in the backlog | — |
| Hardware | Out-of-band management (IPMI) | Accept risk | **Accepted risk** | [0008](adr/0008-out-of-band-management-risk-accepted.md) |
| Hardware | 10G NIC / switch redundancy | Accept risk for now | **Accepted risk** | [0009](adr/0009-nic-switch-redundancy-risk-accepted.md) |
| Hardware | Proxmox boot disk redundancy | Include — ZFS mirror, full reinstall | **Implemented** — answer files in `proxmox-host/` | — |
| Hardware | Proxmox host provisioning | Include — automated answer-file ISO install | **Implemented** — `proxmox-host/` | — |
| Hardware | Traffic segregation | Include — 10G for Longhorn/cluster, 1G for mgmt/ingress (VLAN-separated) | **Implemented** — bridges and VM NICs in `opentofu/proxmox-network` | — |
| Network/Platform | Time synchronization | Include — chrony on all nodes, router as NTP source | **Implemented** — chrony in the Ansible `common` role | — |
| Network/Platform | DNS & certificate issuance | Include | **Implemented** — Cloudflare in OpenTofu, cert-manager DNS-01 | [0007](adr/0007-dns-certs-cloudflare.md) |
| Network/Platform | Container registry cache | Harbor | **Planned** — not deployed; images come straight from upstream registries | [0017](adr/0017-harbor-over-plain-registry-mirror.md) |
| Cluster/GitOps | Kubernetes distribution | RKE2 | **Implemented** | [0001](adr/0001-why-rke2-over-k3s.md) |
| Cluster/GitOps | Storage | Longhorn | **Implemented** — installed by Ansible as an RKE2 HelmChart | [0002](adr/0002-why-longhorn-over-ceph.md) |
| Cluster/GitOps | GitOps delivery | ArgoCD over Flux | **Implemented** — app-of-apps, 15 Applications | [0003](adr/0003-argocd-app-of-apps.md), [0011](adr/0011-argocd-over-flux.md) |
| Cluster/GitOps | Secrets management | SOPS + age | **Implemented** — decrypted on the operator workstation, injected by Ansible; no in-cluster decryption | [0004](adr/0004-sops-age-secrets.md) |
| Cluster/GitOps | Infrastructure-as-Code tool | OpenTofu over Terraform | **Implemented** | [0010](adr/0010-opentofu-over-terraform.md) |
| Cluster/GitOps | OpenTofu Proxmox provider | bpg/proxmox over telmate/proxmox | **Implemented** | [0012](adr/0012-bpg-over-telmate-proxmox-provider.md) |
| Cluster/GitOps | CNI | Canal over Cilium | **Implemented** | [0013](adr/0013-canal-over-cilium.md) |
| Cluster/GitOps | Reconstructability audit | Include — checklist run per app before onboarding | **Planned** — no checklist exists in the repository | — |
| Cluster/GitOps | Repository resilience | Include — mirrored to self-hosted Gitea/GitLab | **Planned** — no mirror set up | — |
| Cluster/GitOps | CI validation | Include — required checks before merge | **Planned** — no workflow exists; only local pre-commit hooks (see ADR-0048) | — |
| Cluster/GitOps | OS patch/reboot orchestration | Kured over unattended-upgrades alone | **Planned** — only `unattended-upgrades` runs; reboots are manual (node-maintenance runbook) | [0015](adr/0015-kured-over-unattended-upgrades-alone.md) |
| Backup | Backup design | Dual-chain, cross-provider, per-run encryption | **Implemented** — OVHcloud + Azure Key Vault, Backblaze B2 + Bitwarden Secrets Manager | [0005](adr/0005-backup-design.md) |
| Backup | Backup orchestration | Kubernetes CronJob | **Implemented** — Helm charts `backup-cronjob`, `app-backup` | [0006](adr/0006-backup-orchestration-cronjob.md) |
| Observability | Monitoring stack | kube-prometheus-stack over VictoriaMetrics, + Loki | **Partial** — kube-prometheus-stack is running; Loki is not deployed | [0016](adr/0016-kube-prometheus-stack-over-victoriametrics.md) |
| Observability | Backup failure/staleness alerting | Include | **Implemented** — `BackupLastRunFailed`, `BackupStaleDaily`, `BackupStaleWeekly` | — |
| Observability | Restore drills | Include — scheduled, automated | **Partial** — one manual drill (2026-11-03); automation is in the backlog | — |
| Observability | Metrics/log retention | Include — explicit limits, sized to available disk | **Partial** — Prometheus 7d / 8 GB set; no log storage yet | — |
| Security | NetworkPolicies | Include — default-deny per namespace, explicit allows | **Partial** — only two policies exist (CoreDNS metrics, app-backup); no default-deny | — |
| Security | Perimeter protection | CrowdSec over fail2ban | **Planned** — not deployed | [0014](adr/0014-crowdsec-over-fail2ban.md) |
| Security | Identity/SSO scope | Entra ID via native OIDC where supported | **Implemented** — Proxmox, ArgoCD, Grafana, Nextcloud | [0018](adr/0018-entraid-sso-integration-scope.md) |
| Security | Auth for services without native OIDC | oauth2-proxy (Longhorn UI, Prometheus/Alertmanager, HAProxy stats) | **Planned** — not deployed. Pomerium covers admin-plane access instead; those UIs are not exposed | [0019](adr/0019-oauth2-proxy-for-unauthenticated-services.md) |
| Security | SSH access SSO | Accept risk (backlogged) — key-based access continues | **Accepted risk** — partly superseded: Pomerium now proxies SSH with Entra login (ADR-0045, ADR-0047) | [0020](adr/0020-ssh-entraid-backlogged.md) |
| Cluster/GitOps | OpenTofu state backend | Self-hosted, bootstrapped first (breaks circular dependency) | **Implemented** — MinIO VM `iapetus` | [0024](adr/0024-self-hosted-opentofu-state-backend.md) |
| Cluster/GitOps | Bootstrap ordering | Explicit documented first-boot sequence | **Partial** — the sequence is in the ADR and `gitops/bootstrap/`; no dedicated runbook in `docs/runbooks/` | [0025](adr/0025-bootstrap-ordering-runbook.md) |
| Cluster/GitOps | Resource governance | Explicit requests/limits + per-namespace ResourceQuotas | **Partial** — requests/limits set on several workloads; no ResourceQuota or LimitRange | [0026](adr/0026-resource-requests-limits-quotas.md) |
| Cluster/GitOps | Dependency freshness | Renovate bot for Helm/image version updates | **Planned** — not configured; versions are set by hand | [0027](adr/0027-renovate-dependency-updates.md) |
| Cluster/GitOps | Disaster-recovery validation | Full tested end-to-end DR runbook | **Partial** — Proxmox reinstall and app-restore runbooks exist, and RKE2 nodes were rebuilt from code; the full end-to-end exercise has not been run or written up | [0023](adr/0023-tested-disaster-recovery-runbook.md) |
| Backup | Backup consistency | Application-consistent (Longhorn freeze hooks) for DB volumes | **Partial** — implemented differently: Nextcloud maintenance mode during the snapshot plus a separate database dump; no Longhorn freeze hooks | [0022](adr/0022-application-consistent-backups.md) |
| Observability | External availability check | Third-party dead-man's-switch heartbeat | **Planned** — not built (ADR-0056 stages 3 and 4) | [0028](adr/0028-external-dead-mans-switch.md) |
| Observability | Certificate renewal monitoring | Explicit alert on renewal failure | **Implemented** — `CertificateExpiresSoon` (under 14 days left) | [0029](adr/0029-cert-renewal-failure-alerting.md) |
| Security | Authorization mapping | Entra ID groups → Kubernetes/ArgoCD/Harbor RBAC | **Partial** — Proxmox ACLs, ArgoCD RBAC, Grafana roles; no Kubernetes RBAC, no Harbor | [0021](adr/0021-entraid-group-authorization-mapping.md) |
| Security | Image provenance | cosign signing + admission-controller enforcement | **Planned** — not implemented | [0030](adr/0030-image-signing-admission-control.md) |
| Network/Platform | VLAN segmentation design | 6 VLANs (HOME/MGMT/CLUSTER/STORAGE/DMZ-INGRESS/EGRESS) | **Implemented** — Proxmox side in OpenTofu; router and switches configured by hand | [0031](adr/0031-vlan-network-segmentation.md) |
| Hardware | Perimeter firewall (RV320) | Accept EOL risk, backlog upgrade | **Accepted risk** | [0032](adr/0032-rv320-eol-risk-accepted.md) |
| Network/Platform | Network device config tracking | Out of IaC scope, manual GUI config only | **Implemented** (as a policy) — network devices are configured by hand | [0033](adr/0033-network-device-config-out-of-iac-scope.md) |
| Cluster/GitOps | Initial rebuild strategy | Greenfield full-cluster rebuild over rolling migration | **Implemented** | [0034](adr/0034-greenfield-rebuild-over-rolling-migration.md) |
| Network/Platform | Naming convention | Four thematic tiers (Belt/Stations/Saturn moons/Ships) under solsys.dev | **Implemented** | [0035](adr/0035-naming-convention.md) |
| Backup | State bucket backup | Simple, single-copy (not full dual-chain) | **Implemented** — `opentofu/backblaze` | [0036](adr/0036-state-bucket-backup.md) |
| Network/Platform | Proxmox host certificates | Individual per-node Let's Encrypt certificates, not wildcard | **Implemented** — `opentofu/proxmox-acme` | [0037](adr/0037-proxmox-host-certificates.md) |
| Cluster/GitOps | MinIO TLS | certbot + Cloudflare DNS-01, provisioned via OpenTofu | **Implemented** — `opentofu/bootstrap-minio` | [0038](adr/0038-minio-tls.md) |
| Security | Proxmox Entra ID OIDC | Single-tenant (toebel.ch), direct-grant auth interim | **Implemented** — `opentofu/proxmox-entraid` | [0039](adr/0039-proxmox-entraid-oidc.md) |
| Network/Platform | Switch SSH key auth | RSA (Comware, no ed25519 support), documented runbook | **Implemented** — as a runbook (manual device config) | [Runbook](runbooks/network-device-ssh-key-auth.md) |
| Cluster/GitOps | RKE2 ServiceLB + Traefik exposure | enable-servicelb, node-external-ip, hostPort fix | **Implemented** | [0040](adr/0040-rke2-traefik-servicelb.md) |
| Security | RKE2 CIS profile hardening | Longhorn pre-exemption, validated via full rebuild | **Implemented** | [0041](adr/0041-rke2-cis-hardening.md) |
| Security | Cross-service RBAC (Captain/Crew/Passenger) | App Roles, domain-prefixed groups, Proxmox first | **Implemented** — Proxmox, ArgoCD, Grafana | [0042](adr/0042-cross-service-rbac.md) |
| Network/Migration | nginx SNI-passthrough bridge | Real public traffic to new stack, zero disruption to existing sites | **Implemented outside this repo** — runs on a pre-existing nginx host that this repository does not manage | [0043](adr/0043-nginx-bridge-migration.md) |
| Network/Security | Uranus moons for special-infra VM tier | Titania/Oberon reserved for DNS+filtering | **Implemented** — naming; the two DNS VMs use it | [0044](adr/0044-uranus-special-infra-naming.md) |
| Network/Security | ZTNA architecture (tool choice deferred) | HAProxy-reused HA, Mars-tier naming, HTTP+SSH scope | **Implemented** — Pomerium chosen and deployed (see 0047) | [0045](adr/0045-ztna-architecture.md) |
| Cluster/GitOps | App-of-apps directory pattern (apps/ vs manifests/) | Avoids dual-ownership conflict from recursive scan | **Implemented** | [0046](adr/0046-app-of-apps-directory-pattern.md) |
| Security | ZTNA (Pomerium) deployment gotchas | Multi-app-registration role assignments, c-ares DNS incompatibility | **Implemented** — `ansible/roles/pomerium` | [0047](adr/0047-ztna-pomerium-deployment.md) |
| Cluster/GitOps | Self-hosted IaC CI/CD pipeline (design only) | GitHub Actions runner, dedicated SOPS key, approval gate | **Planned** — design only; no workflow or runner exists | [0048](adr/0048-iac-pipeline-architecture.md) |
| Applications | Rocinante (Nextcloud) first deployment | CloudNativePG, real mistakes caught, PSA exemption | **Implemented** — runs live | [0049](adr/0049-rocinante-nextcloud-deployment.md) |
| Security | Require App Role assignment on all Service Principals | Real gap: any tenant user could authenticate, verified fix with test identity | **Implemented** — `opentofu/entraid` | [0050](adr/0050-entra-id-app-role-assignment-required.md) |
| Network | Router replacement (RV320 → MikroTik) | Faithful config translation, WireGuard migration, IPv6 disabled | **Planned** — configuration written and tested in isolation (`opentofu/medina`); not in service, the RV320 is still the perimeter | [0051](adr/0051-mikrotik-router-replacement.md) |
| Cluster/GitOps | RKE2 node VM CPU type | x86-64-v2-AES instead of qemu64, applied live via qm set, one node at a time | **Implemented** | [0052](adr/0052-rke2-node-cpu-type.md) |
| Network/Platform | QEMU guest agent | Installed and enabled on every VM, by default in the OpenTofu module and in the Ansible common role | **Implemented** | [0053](adr/0053-qemu-guest-agent-on-all-vms.md) |
| Platform | Per-app backup | Hard maximum age (13 days, privacy by design), dedicated prefix-scoped credentials per app, chart app-backup | **Implemented** | [0054](adr/0054-per-app-backup-with-hard-maximum-age.md) |
| Platform | Longhorn orphan cleanup | Orphaned replica data is deleted automatically after 1 day (was off: an orphan kept a volume degraded for 8 days), set via Ansible Settings | **Implemented** | [0055](adr/0055-longhorn-orphan-auto-deletion.md) |
| Observability | Monitoring concept | kube-prometheus-stack staged, urgent-only e-mail alerts (mission-control@), Grafana behind Pomerium with Entra login, control-plane scrape off on RKE2 | **Partial** — metrics, dashboards and urgent e-mail alerts are running; heartbeat, push notifications and Loki (later stages) are not built | [0056](adr/0056-monitoring-concept.md) |