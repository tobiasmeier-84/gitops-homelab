# ADR-0055: Longhorn deletes orphaned replica data automatically

**Status:** Accepted - 2026-12-03

## Context
While pallas (hosts rhea) was down for a week, Longhorn dropped the replica objects of a
volume and left their data directories on the disks. These directories are "orphans":
data on a disk without a replica object. They still count as used space, so the replica
of the Nextcloud volume could not be scheduled again (ReplicaSchedulingFailure) and the
volume stayed degraded for 8 days after pallas was back. The orphans had to be found and
deleted by hand. The setting `orphan-resource-auto-deletion` was empty (= off).

## Decision
- `orphan-resource-auto-deletion = replica-data`: orphaned replica data directories are
  deleted by Longhorn. Orphaned engine/replica instances are NOT included.
- `orphan-resource-auto-deletion-grace-period = 86400` (1 day, default 300 s): an orphan
  is deleted a day after it was detected, not within minutes.
- Ansible role `longhorn`: two Setting objects like `storage-network`, tag
  `longhorn_orphan`, applied with `ansible-playbook site.yml --tags longhorn_orphan
  --limit rke2_nodes`. Settings that are set as Setting objects survive the Helm chart's
  rule that default settings only apply on a fresh install.

## Consequences
- A degraded volume is no longer blocked for long by leftover data: the space is
  released after at most a day plus the next scan.
- Risk: if the Longhorn replica objects are ever lost while the disks are intact (a
  restore of the cluster state, a wrong delete of `replicas.longhorn.io`), the data
  directories look like orphans and would be deleted after the grace period. The
  1-day grace period is the time to notice. Procedure in that case: set the setting to
  empty first, then restore. Disaster recovery must not be started without that step.
- Orphans are still created by the Longhorn manager as `orphans.longhorn.io` objects, so
  they stay visible (`kubectl -n longhorn-system get orphans.longhorn.io`) until deleted.
- Rollback: set the value to empty, or remove the two tasks and set the Settings by hand.
