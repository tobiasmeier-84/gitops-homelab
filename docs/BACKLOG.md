# Backlog

Every deliberately deferred item across this build, consolidated in one
place so it survives session/memory boundaries. Check this file before
considering the project "done" — nothing here blocks current progress,
but each item was a conscious trade-off worth revisiting eventually.

## Hardware

- **UPS automated graceful shutdown (NUT)** — UPS itself is in place;
  automatic graceful shutdown signaling to all 3 hosts on low battery is
  not yet configured. (Decision log, hardware layer)
- **10G NIC / switch redundancy** — hardware exists to support this
  (2x switches, dual-port card), not yet wired for redundancy.
  ([ADR-0009](adr/0009-nic-switch-redundancy-risk-accepted.md))
- **Possible 6th SATA SSD / 3rd NVMe upgrade** — mentioned as a
  possibility to check on, never confirmed either way. Worth a follow-up
  to see if it's feasible and whether it changes the storage layout.

## Network / Perimeter

- **RV320 firewall replacement** — EOL hardware at the internet-facing
  perimeter, risk knowingly accepted for now.
  ([ADR-0032](adr/0032-rv320-eol-risk-accepted.md))

## Identity / Access

- **SSH-to-Entra-ID** — key-based SSH access continues; centralized
  SSO/audit logging for SSH deferred until multiple admins or a real
  audit requirement exists.
  ([ADR-0020](adr/0020-ssh-entraid-backlogged.md))
- **Narrower custom Proxmox role for `terraform@pve`** — currently uses
  the broad `Administrator` role (required for `Sys.Modify`/disk
  operations, which `PVEAdmin` doesn't cover). A tighter custom role
  scoped to exactly what's needed is a reasonable hardening step, not
  yet done. (`opentofu/bootstrap-storage/README.md`)

## Secrets / State

- **OpenTofu native state encryption** — one of the two original reasons
  OpenTofu was chosen over Terraform, not yet actually enabled. State
  files (e.g. `bootstrap-minio`'s) currently contain some secrets in
  plaintext (the MinIO root password, for one) since `sensitive = true`
  only hides values from CLI output, not from the state file itself.
  ([ADR-0010](adr/0010-opentofu-over-terraform.md),
  [ADR-0036](adr/0036-state-bucket-backup.md))
- **`/etc/state-backup/rclone.conf` on `iapetus` holds B2 credentials in
  plaintext** — protected only by filesystem permissions (root-only,
  `chmod 600`), not encrypted at rest. Same underlying gap as state
  encryption above; worth solving together rather than separately.
  ([ADR-0036](adr/0036-state-bucket-backup.md))

## Reserved, not yet assigned

- **Earth / Mars naming space** — deliberately held in reserve with no
  assigned meaning, for a future use not yet identified (e.g. a genuine
  staging environment). ([ADR-0035](adr/0035-naming-convention.md))

- [x] **RESOLVED** — Proxmox Entra ID group-based authorization implemented
      via App Roles + `proxmox_realm_openid`/`proxmox_virtual_environment_group`/
      `proxmox_acl`, fully OpenTofu-managed. Old direct per-user grant
      removed and confirmed unnecessary via a clean logout/login test.
      See [ADR-0042](adr/0042-cross-service-rbac.md).

## IaC retrofit — manual steps to bring under OpenTofu management

Several early setup steps were done manually before we established the
discipline of checking provider schemas before building. Retrofit list,
worked through incrementally:

- [x] Cloudflare DNS records — imported into OpenTofu management
      (`opentofu/cloudflare/`)
- [x] Entra ID App Registration — imported (`opentofu/entraid/`); client
      secret itself remains unmanaged (can't be read back via API)
- [x] Backblaze B2 bucket — imported (`opentofu/backblaze/`)
- [ ] **Backblaze B2 application key management** — the
      `homelab-state-backup` key (in active use by `iapetus`'s backup
      script) is not managed by OpenTofu. Same reasoning as the Entra ID
      client secret: the actual secret value can't be read back via B2's
      API once created, only metadata. Could still manage the key's
      *shape* (capabilities, bucket restriction, name) via `b2_application_key`
      even without capturing the live secret — worth doing for
      documentation/drift-detection value, similar to the Entra ID
      secret-rotation follow-up.
- [ ] **Proxmox ACME config — check whether `bpg/proxmox` has native ACME
      resources** (the changelog references ACME-related attributes,
      never actually checked). Currently a manual `pveum`/SSH process
      documented in `proxmox-host/README.md`.
- [ ] Azure Key Vault — never actually built at all yet (ADR-0005 gap),
      automatable via `azurerm` provider

## Documentation updates needed after the IaC retrofit

As each manual setup step gets retrofitted into OpenTofu, the
**existing README documentation still describes the old manual process**
and needs updating to match — otherwise the docs actively mislead anyone
(including future us) trying to rebuild from scratch. Needs a pass over:

- `opentofu/cloudflare/README.md` — doesn't exist yet; needs writing to
  describe the actual DNS-record-import workflow
- `opentofu/entraid/README.md` — doesn't exist yet; needs writing
- `opentofu/backblaze/README.md` — doesn't exist yet; needs writing
- `opentofu/bootstrap-minio/README.md` — still describes manually
  creating the B2 bucket via the console; now contradicts the actual
  OpenTofu-managed process in `opentofu/backblaze/`
- `proxmox-host/README.md` — the Entra ID and ACME sections describe
  manual `az`/`pveum` steps; the Entra ID App Registration piece is now
  partially superseded by `opentofu/entraid/`

- **`pallas`'s STORAGE port (`enp1s0f1`/`anderson` XGE1/0/28) had a
  defective/mismatched transceiver** — reported `Vendor Name: HPE` with
  no `Ordering Name` (unlike 3 other working HPE modules on the same
  switch, which all show one) and an unusually short reported distance
  (0.51m vs. the expected several meters). Root cause was a bad/wrong
  individual unit, not a vendor or driver compatibility issue — 3
  different vendors (TE Connectivity, generic OEM `SFP-10G-CU1M`, HPE
  JD09X-series) all confirmed working elsewhere on identical hardware.
  **Fix in progress**: replacement `SFP-10G-CU1M`-style DAC ordered,
  expected within ~2 days. Once installed:
  1. Verify link: `ethtool -m enp1s0f1` on `pallas`, `display transceiver
     interface te 1/0/28` on `anderson`
  2. Set jumbo-frame MTU: `pvesh set /nodes/pallas/network/enp1s0f1
     --type eth --mtu 9000` then `pvesh set /nodes/pallas/network`
  3. In `opentofu/proxmox-network/main.tf`: remove the `pallas`
     exclusion from `node_bridge_pairs` and add `pallas` back to
     `null_resource.storage_interface_mtu`'s `for_each`
  4. `tofu plan` / `tofu apply`

- [x] **RESOLVED** — `pallas`'s STORAGE port had a defective transceiver
    (blank Ordering Name, non-standard reported distance). Replaced
    with a genuine Intel-branded DAC (`821-24-071-02`), confirmed
    working via kernel probe, switch MAC table, and live traffic.
    `vmbr2`/MTU 9000/`rhea`'s STORAGE NIC all completed.

- **Proxmox VE / Debian host CIS hardening** — no official CIS benchmark
  exists for Proxmox VE itself (confirmed via Proxmox's own community
  forum). Community consensus is to extend the CIS Debian Linux
  Benchmark with Proxmox-specific additions, but multiple sources warn
  this risks breaking cluster communication (corosync/pmxcfs) or ZFS
  functionality if applied without careful, tested adaptation — several
  community-maintained guides explicitly flag controls as "not yet
  validated." Needs a dedicated, carefully-tested effort, not a quick
  script run. The Debian-based VM guests (RKE2 nodes, HAProxy trio) are
  a safer, more direct fit for the standard CIS Debian Benchmark, since
  they carry no Proxmox-specific services.
- **FIPS 140 applicability** — not researched in depth. Debian mainline's
  FIPS tooling maturity is unclear (unlike RHEL's first-class "FIPS
  mode"). Typically a compliance requirement for regulated/government
  environments; unclear whether it's relevant to this project's actual
  goals. Needs proper research before any decision, not a shallow
  answer.

- **`external-dns`** — DNS records for new apps are currently added
  manually via `opentofu/cloudflare/` (one commit per app). Genuinely
  tied to completing the Crew tenant self-service story (ADR-0042/0043)
  — a tenant deploying their own app via their own git repo shouldn't
  need the platform owner to manually add a DNS record every time.
  `external-dns` watches Ingress resources and creates/updates Cloudflare
  records automatically. Worth its own deliberate setup, not bundled
  into a smaller task.

- **ZTNA for admin-plane interfaces (Proxmox, and future Harbor/Grafana
  admin UIs)** — only reachable from internal VLANs today; a demo/recruiter
  identity can't log in remotely without VPN. Direct port-forwarding
  rejected (hypervisor management planes shouldn't be internet-facing
  regardless of account scoping). Candidates, not yet decided:
  Cloudflare Access (free tier, proprietary, reuses existing Cloudflare
  setup + Entra ID), Pomerium (open source, self-hosted, native OIDC),
  Pangolin (open source, newer, Cloudflare-Tunnel-alternative — maturity
  unconfirmed). Decide when actually prioritized.

- **`external-dns`** — **priority raised**: no longer just convenience,
  now a genuine blocker for full self-service (see the tenant
  onboarding runbook, `docs/runbooks/tenant-onboarding.md`, and
  ADR-0046). Without it, every new tenant hostname needs a manual
  OpenTofu commit to `opentofu/cloudflare/`, breaking the "deploy via
  git alone" promise for the DNS piece specifically. Watches Ingress
  resources, creates/updates Cloudflare records automatically.

- [x] **RESOLVED** — Deimos's `/etc/hosts` workaround removed now that
      internal DNS (CoreDNS on Titania/Oberon) is confirmed reliable.
      See ADR-0047.

- **Confirm HPE Comware's actual SSH CA-certificate support** — Native
  SSH access via Pomerium was not attempted for `medina`/`anderson`
  after research strongly suggested (though didn't definitively
  confirm) that Comware's SSH server only supports classic per-key
  `public-key peer import sshkey` authentication, not OpenSSH-style
  `TrustedUserCAKeys`/CA-signed certificates. Jump-Host mode was used
  instead (see ADR-0045/0047), which requires no switch-side changes
  and fully avoids this risk. If ever revisited: test on ONE switch
  only, with confirmed console/serial access as a fallback before
  making any change — a misconfigured SSH auth mechanism on production
  network switches risks losing management access entirely, a more
  severe blast radius than any VM-level mistake.

## Found during the CPU-type rollout (2026-11-02)

- **`tofu plan`/`apply` for `environments/prod` fails at refresh** - the USB media
  disk of rhea (`scsi7`, `rhea-media.tf`) has a stable name ending in `-0:0`. The
  bpg provider splits disk specs at the first colon, treats
  `/dev/disk/by-id/usb-...-0` as a datastore and gets HTTP 501 from the storage
  API. Probably broken since 2026-10-23; it fails safe. Workaround:
  `tofu plan -refresh=false`. Fix: a colon-free udev symlink for the disk on pallas
  (in `proxmox-host-config`), then point `scsi7` at it while rhea is stopped; or an
  upstream provider issue.
- [x] **RESOLVED 2026-11-03** - ADR-0052 phase 2: all VMs run `x86-64-v2-AES`, module
      default flipped, `iapetus` set in `bootstrap-minio`.
- **Stale `canterbury` storage reference** - `qm` on pallas prints `storage
  'canterbury' does not exist` (zpool is gone). Find and remove the reference
  (`/etc/pve/storage.cfg` or a VM's cloud-init drive).
- **Backup pipeline, naming and robustness** - `uploadEnabled` only switches the
  prepare job into TEST MODE; it does not stop the upload (a night of the network
  test was lost to this). Rename it (e.g. `testMode`) or add a real upload
  suspend. The upload job downloads `bws` from GitHub on every run, which fails
  when the network is down; bake it into the image or retry.
- **Network instability on the powerline link cluster <-> `tycho`** - outages
  also without any backup traffic (e.g. 2026-11-01 21:xx). Real fix is a cable to
  the new router ([ADR-0051](adr/0051-mikrotik-router-replacement.md)). Until
  then: upload window starts 01:05 and the upload is capped at 3000 KB/s
  (`gitops/apps/rocinante-backup/application.yaml`, marked TEMPORARY); at that rate
  one backup takes about three nights. Revisit both after the cable.
- **`rocinante-stage` volume has one replica** (on rhea) - draining rhea needs the
  temporary Longhorn drain policy in the node-maintenance runbook. Acceptable for
  staging data; revisit if it ever holds the only copy of a backup for long.

## Backup baseline / template (ADR-0054)
- One shared backup baseline for every app: merge `app-backup` and `backup-cronjob` so both use one
  script library (today it is duplicated). Goal: a new app is a values file.
- One central `backup_apps` list that drives all four stacks (OVH, B2, Azure, Bitwarden) and the
  Ansible secrets role; today the app is named in each.
- OVH: no lifecycle backstop (provider has none) - add via the S3 API or a CronJob; check that
  bucket versioning is off (`aws s3api get-bucket-versioning`).
- Expiry/rotation: Azure client secret and Bitwarden access token expire (1 year) - add a reminder
  and a rotation procedure.
- App-specific verify hook in the worker (e.g. `PRAGMA integrity_check` on the restored SQLite copy).
- Restore drill done 2026-11-03 (both chains, isolated app copy). Open: restore over the live volume; make the drill a script or Job (docs/runbooks/app-backup-restore.md).
- Bitwarden project/machine account are manual - revisit when the provider supports them.
- Rename `uploadEnabled` in `backup-cronjob` (misleading name) when the baseline is merged.

## OS lifecycle (found 2026-11-05)

- **Debian 12 (bookworm) to Debian 13 (trixie) on all 10 VMs, before 2028-06-30.** All VMs
  run bookworm 12.15 (kernel 6.1). Regular security support ended 2026-06-10; since July
  2026 the LTS team provides security updates, until 2028-06-30. Unattended-upgrades keeps
  working until then (no reboot, no stability risk for the moment), so this is planning, not
  an emergency. Needs an ADR before work starts. Points to settle:
  **Direction (2026-11-05): replace, do not upgrade in place.** Prepare the trixie image and
  everything else in IaC, stop and rename the old VM in Proxmox, `tofu state rm` the old
  resource (the module has `ignore_changes = all`, so `tofu apply` never replaces a running
  VM, and `-replace` would destroy the old disks: no rollback), apply to create the new VM
  under the same name and IP, run Ansible. Keep the old VM stopped as a rollback until the
  new one has proven itself, then delete it. The old VM must be OFF before the new one
  starts (IP, MAC, DNS, keepalived). New SSH host keys are expected (known_hosts, Proxmox
  SSH CA). Easy (stateless): DNS pair, HAProxy trio, `deimos` (needs its secrets again).
  Exceptions: `iapetus` holds the MinIO data including the OpenTofu state (data move or a
  separate data disk first; its stack is `bootstrap-minio`); the RKE2 nodes carry physical
  disks passed through for Longhorn (`enceladus`, `mimas`, `rhea`; `rhea` also the USB media
  disk): the new VM gets the same disks, the `longhorn-disk` role must not reformat them,
  and each node leaves and rejoins etcd and Longhorn, one at a time, following
  docs/runbooks/node-maintenance.md. Open points:
  an order that starts with the least critical VM (a DNS server, e.g. `oberon`) and ends with
  the RKE2 nodes one at a time, following docs/runbooks/node-maintenance.md; the kernel
  change 6.1 to 6.12 against the x86-64-v2-AES CPU type and the Longhorn/RKE2 versions in
  use; third-party repositories (Pomerium, HAProxy/keepalived sources, MinIO, RKE2) need a
  trixie-compatible build before their VM moves. Check the Proxmox hosts' own release
  separately (a different upgrade path).
- **Pomerium 0.33.3 to 0.34.0 on `deimos`** (apt shows it as upgradable; not a security fix, so
  unattended-upgrades does not install it). Read the release notes for config or breaking
  changes first, upgrade `deimos` alone, then test the console/shell through ZTNA (the
  `allow_websockets` routes), the Nextcloud and Proxmox logins and the policies.

- **Nextcloud weekly backup (rolling rule, 2026-12-03):** with the capped upload a backup needs about three
  nights, so the fixed Friday weekly was mostly skipped. `retention.weeklyEveryDays: 6` makes the first prepare
  run that starts the weekly one when no complete weekly younger than 6 days exists in either chain (decided in
  the stage-check pod, read by the orchestrator). The upload cap stays until the fibre-optic cabling is in
  place (powerline link cluster <-> tycho is the bottleneck, not the router); then reconsider the schedule and
  retention. The prepare check now runs daily at 08:15 (after the upload window closes at 08:00), so a new
  backup starts the day after the previous upload finished. Open: a skipped prepare run is silent (exit 0); a missing weekly is only visible in the buckets.

- **Monitoring follow-ups (2026-12-03, ADR-0056):** (1c) ServiceMonitors + dashboards for Longhorn, ArgoCD and the backup
  CronJobs; (2) urgent alert rules + Alertmanager e-mail receiver (secret role `alert-smtp-secret`); (3) external
  heartbeat and a Proxmox-side node/quorum check; (4) ntfy; (5) Loki + syslog + SNMP. RKE2 control-plane metrics
  (etcd, scheduler, controller-manager, kube-proxy) are not scraped: set `etcd-expose-metrics: true` and the
  `*-arg: bind-address=0.0.0.0` options in the RKE2 config, restart the servers one at a time, then enable the targets.

## Monitoring stage 2 follow-ups
- Own alert rule for `rocinante-upload` (several nights per big backup; alert on "stuck for N days", not on job age).
- Real backup freshness metric (newest complete archive per chain from the worker), replacing "job succeeded".
- Certificates issued by certbot on deimos (Pomerium wildcard-style names) are not covered by the cert-manager rule: add a TLS probe (blackbox) in stage 3.
- Proxmox hosts via node-exporter + pve-exporter (task #23); network devices + weather map (task #24).

## Proxmox follow-ups
- Proxmox firewall is disabled (node-exporter 9100 is only reachable because it is bound to the management IP); restrict 9100/8006 to the RKE2 nodes at network level (MikroTik) or enable pve-firewall carefully (lock-out risk).
- Tag the infrastructure VMs (triton, nereid, proteus, titania, oberon, deimos, RKE2 nodes) `critical` in Proxmox so ProxmoxCriticalGuestStopped covers them.
- The RV320 e-mail ping is the only external check until stage 3 (heartbeat); when it is switched off there is no outside view of a total outage.

## Network monitoring follow-ups
- Weather map (Grafana Canvas) once the interface names of the real links are known from the SNMP data.
- AirPort AP01: ping only; SNMP v2c would need the Windows AirPort Utility 5.6.1 and violates the client-subnet policy, so not planned.
- Third-party device monitoring through syslog (Loki + Alloy, TLS where the device supports it): stage 5.
- At the MikroTik cutover: new SNMPv3 profile for RouterOS, swap device names, move the ICMP rule into opentofu/medina.
- RV320 SNMP removed (web UI overload); retry only if the router stays. Switches SNMPv3 still failing with `wrong digest` (auth password mismatch), debug with snmpget from a MGMT host.
- RV320 SNMPv3 uses one secret for auth and privacy (see ADR-0056); unused `priv_password` in snmp-rv320.enc.yaml can be removed. RV320 may only expose 32-bit counters: check the dashboard queries (ifHC*) against it.
