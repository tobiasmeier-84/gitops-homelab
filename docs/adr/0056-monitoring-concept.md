# ADR-0056: Monitoring concept - kube-prometheus-stack, urgent-only e-mail alerts, Grafana behind Pomerium

**Status:** Accepted - stage 1 (2026-12-03)

## Context
pallas (hosting rhea) was down for a week and nobody noticed until the Nextcloud backup did not run. A volume then
stayed degraded for 8 days (ADR-0055). ADR-0016 had chosen kube-prometheus-stack + Loki and ADR-0028 an external
dead-man's switch, but nothing was deployed. Requirements: one small dashboard (nodes, Nextcloud + forscher backups,
ArgoCD apps, Longhorn), notifications ONLY for urgent cases, a node-down check that does not die with the cluster,
syslog of the network devices as a nice-to-have.

## Decision
- Stack: kube-prometheus-stack (ADR-0016), chart pinned to 93.4.1 (a release that is two weeks old, not the newest).
- Sizing: about 350m CPU requested for everything, memory limits, no CPU limits; Prometheus 7 days / 8 GB on a
  single-replica volume (`longhorn-general-single-replica`), soft node affinity away from mimas. The nodes have 32 GB RAM
  each; the scarce resource is CPU requests (60-72 % already requested).
- Staged: 1 core stack + Grafana (this ADR), 1c Longhorn/ArgoCD/backup scrape + dashboards, 2 urgent alerts, 3 external
  heartbeat + Proxmox-side node check + Proxmox notifications, 4 ntfy, 5 Loki + syslog (MikroTik, switches) + SNMP.
- Notifications: e-mail first from `mission-control@solsys.dev` (own cyon mailbox, mail.cyon.ch:465), ntfy as second
  receiver later. Subject prefix by category, set by a rule label: `[belt]` infrastructure, `[un]` admin (backups, certs,
  ArgoCD), `[mcrn]` security. Only `severity=urgent` is mailed; everything else is dashboard-only.
- Access: Grafana only through Pomerium (`grafana.mcrn.solsys.dev`, admin plane, like Proxmox) with native Entra OIDC:
  new app `grafana-belt`, roles `belt.captain/crew/passenger` -> Grafana Admin/Editor/Viewer, `role_attribute_strict`.
  A local break-glass admin exists (secret from Ansible, env `grafana_admin_password`).
  The Pomerium certificate (role `pomerium`, certbot DNS-01) is expanded with the name `grafana.mcrn.solsys.dev`.
- Namespace `monitoring` is pod-security `privileged` (node-exporter needs hostNetwork/hostPID/hostPath); only this namespace.
- RKE2 control-plane targets (etcd, scheduler, controller-manager, kube-proxy) are disabled: RKE2 binds their metrics to
  localhost, so the default targets would be permanently down and fire false alerts. Enabling them needs an RKE2 config
  change and a control-plane restart (BACKLOG).
- Secrets: namespace and secrets are created by the Ansible role `monitoring-secrets` from environment variables, before
  ArgoCD syncs the app.

## Consequences
- The monitoring runs in the cluster it watches. Node-down and a dead cluster are covered by the external parts of stage 3
  (ADR-0028 heartbeat, Proxmox-side check), not by this stack.
- Grafana login depends on Entra ID and Pomerium (deimos, no HA, ADR-0047); the local admin is the way in when they fail.
- One more rollout path: Entra (tofu) -> DNS (tofu) -> HAProxy + Pomerium (Ansible) -> secrets (Ansible) -> app (git push).
- Rollback: delete the ArgoCD app and the namespace; the CRDs may stay. Remove the Pomerium route and the HAProxy line.


## Addendum 2026-12-03: the stack survives the loss of one node
All first-stage pods and volumes had landed on rhea, the node that failed last week. Now:
- Prometheus runs twice (hard pod anti-affinity, independent scraping, Service with ClientIP session affinity so graphs
  do not flip); Alertmanager runs three clustered replicas, one per node.
- Their volumes use the new StorageClass `longhorn-general-local` (1 replica, strict-local, WaitForFirstConsumer): each
  instance keeps its data on its own node and the application provides the redundancy. Replicating Prometheus data
  through Longhorn as well would only multiply its writes.
- Grafana stays one pod on a 3-replica volume (`longhorn-general`), because it is tiny and Grafana would need a shared
  database for two replicas. It restarts on another node after a node loss (about 6-7 minutes).
- That needs the Longhorn setting `node-down-pod-deletion-policy = delete-both-statefulset-and-deployment-pod`
  (default `do-nothing`): pods of a down node are deleted so their volumes are released. It is cluster-wide, so
  other Deployments on RWO volumes (Nextcloud) fail over the same way. Never decided before; the pallas outage showed the gap.
- Risk: with a flapping node, pods are deleted and rescheduled. Accepted: the volumes keep 3 replicas.

## Addendum: Stage 1c (scrape targets and overview dashboard)

A separate Application `monitoring-config` (gitops/manifests/monitoring) holds PodMonitors for Longhorn managers (port `manager`) and all ArgoCD components (port `metrics`) plus the provisioned dashboard "Homelab overview". PodMonitors are used so no chart value (metrics.enabled) or Service is needed. Backup tiles show Job results only; real data freshness and alerting follow in stage 2.

RKE2's default NetworkPolicy in kube-system allows only port 53 to CoreDNS; the NetworkPolicy `allow-prometheus-coredns-metrics` (monitoring-config) opens 9153 for Prometheus only. argocd-dex-server is excluded from scraping (unused).

## Addendum: Stage 2 (urgent alerts by e-mail)

- Alertmanager sends e-mail via mission-control@solsys.dev (cyon, port 465) to admin@solsys.dev, ONLY for `severity=urgent`; the subject prefix is the `domain` label ([belt] infrastructure, [un] admin/monitoring, [mcrn] security/certificates). Everything else (e.g. KubeCPUOvercommit) stays on the dashboard.
- The SMTP password lives in `ansible/secrets/alertmanager-smtp.enc.yaml` (SOPS), becomes the Secret `alertmanager-smtp` (Ansible, tag monitoring_secrets) and is read by Alertmanager as a file.
- Backups are monitored by tag: CronJobs carry `homelab.solsys.dev/backup: daily|weekly` (chart value `backupTier`, default daily); generic rules cover every labelled CronJob (last run failed, stale > 36 h / 8 days). `rocinante-upload` is deliberately NOT labelled: its job spans several nights for a big backup, so a generic age rule would raise false alarms. It needs its own rule.
- The rules prove that a JOB succeeded, not that the data is fresh. A real freshness metric is on the BACKLOG.

## Addendum: Proxmox hosts
- node-exporter (Debian package) on ceres/eros/pallas via Ansible role `proxmox-monitoring`, bound to the management IP only (the Proxmox firewall is disabled; filtering is a network-level job, see BACKLOG).
- Read-only Proxmox user `prometheus@pve` (role PVEAuditor on /) is created by the same role. Its API token is created ONCE by hand and goes straight into `ansible/secrets/pve-exporter.enc.yaml` (SOPS) without being displayed; Ansible turns it into the Secret `pve-exporter-credentials`.
- `prometheus-pve-exporter` runs as a pod in the monitoring namespace (read-only API). Per-node metrics are scraped from all three nodes, cluster metrics from one.
- Urgent alerts (prefix [un]): host down, node offline, quorum lost, storage over 85%; guests tagged `critical` in Proxmox alert when stopped (tag-based).

## Addendum: Detail dashboards
Besides "Homelab overview" there are four detail dashboards (ConfigMaps in gitops/manifests/monitoring, picked up by the Grafana sidecar): Proxmox and VMs, Kubernetes cluster (including "does everything fit if the biggest node fails"), ArgoCD and backups (tag-based), Longhorn storage. All are tagged `homelab`, so each shows a link bar to the others. Built from metrics verified on the running Prometheus; extras planned: HAProxy, PostgreSQL (CloudNativePG), CoreDNS, network.

## Addendum: Network monitoring
- **Policy:** any monitored device in the client (HOME) subnet is checked only via ping or encrypted traffic (SNMPv3, SSH, TLS syslog). Today that is ping only (4 devolo adapters, AirPort AP01). Plain syslog is acceptable only inside the MGMT VLAN.
- **MGMT devices** (RV320 `tycho` 10.10.10.1, switches `medina` 10.10.10.2 and `anderson` 10.10.10.3): ping (blackbox_exporter) and SNMPv3 authPriv: switches SHA/AES-256 (strongest the HPE 5130 offers), RV320 SHA/AES-128 via snmp_exporter; separate credentials per device class (RV320 limited to 16 characters), SOPS files snmp-rv320.enc.yaml and snmp-switches.enc.yaml, Secret `snmp-exporter-auth`. **RV320: SNMPv3 with one shared secret (2026-12-04)**: the RV320 accepts SHA/AES only when the AES key equals the auth password (verified with snmpget; a separate privacy password never works), so the profile uses the auth password for both and `priv_password` in snmp-rv320.enc.yaml is unused. Failing v3 polling made the router's web interface unresponsive once, so it is polled every 120 s. SNMP on the switches is restricted by ACL to 10.10.10.0/24.
- **Reaching HOME:** the nodes' default route is the EGRESS interface (ADR-0031), so probes to 192.168.101.x leave with 10.10.50.41-43. A manual RV320 rule allows ICMP only from those addresses to the five device addresses (ADR-0033); the same rule belongs in `opentofu/medina` when the MikroTik replaces the RV320.
- **Alerts:** gateway/switch ping failure is urgent ([belt]); home devices, SNMP failures and internet loss are dashboard-only. Syslog and logs: stage 5 with Loki.
- Device names tycho/medina swap at the MikroTik cutover (ADR-0051); labels `role` stay stable, names are updated in scrapeconfigs-network.yaml then.
