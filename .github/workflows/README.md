# CI workflows

**Status: planned, not implemented.** There are currently no GitHub Actions workflows in this repository. This directory contains only this file. Checks run locally through the pre-commit hooks in [`.pre-commit-config.yaml`](../../.pre-commit-config.yaml), and nothing is enforced on merge.

The CI design is recorded in [ADR-0048](../../docs/adr/0048-iac-pipeline-architecture.md) (status: proposed, design only). Open work is tracked in [`docs/BACKLOG.md`](../../docs/BACKLOG.md).

## Planned workflows

| Workflow | Purpose | State |
|---|---|---|
| `opentofu-ci.yml` | `tofu fmt`, `validate` and `plan` on pull requests touching `opentofu/` | Planned |
| `ansible-lint.yml` | `ansible-lint` on pull requests touching `ansible/` | Planned |
| `kubeconform.yml` | Schema validation of the manifests under `gitops/` | Planned |
| `backup-image.yml` | Build and push the backup CronJob image from `backup/image/` to ghcr.io, tagged by commit SHA | Planned; `backup/image/` currently holds only a README, and the backup scripts run from ConfigMaps in `gitops/charts/` |
| `mirror.yml` | Push the repository to a secondary self-hosted remote (Gitea or GitLab) | Planned; no mirror exists yet |

Once these workflows exist and are configured as required checks, this file should be updated to describe them as implemented.