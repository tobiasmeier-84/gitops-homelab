# monitoring

ArgoCD Application `monitoring` (kube-prometheus-stack 93.4.1, ADR-0056), stage 1: Prometheus, Alertmanager
(no notifications yet), Grafana, node-exporter, kube-state-metrics.

- Grafana: https://grafana.mcrn.solsys.dev (Pomerium + Entra ID app `grafana-belt`, roles belt.captain/crew/passenger =
  Admin/Editor/Viewer). Break-glass local admin: `/login?disableAutoLogin=true`.
- Secrets and the namespace come from the Ansible role `monitoring-secrets` (tag `monitoring_secrets`) before the sync.
- etcd/scheduler/controller-manager/kube-proxy scraping is off on purpose (RKE2 binds them to localhost), see BACKLOG.

