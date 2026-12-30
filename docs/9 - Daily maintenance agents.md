# 9. Autonomous maintenance agents

Codex runs directly on the homelab's self-hosted GitHub runner. Instructions live in
`.github/agent-prompts/maintenance-contract.md` and the two task-specific Markdown files.
There is no custom planner, proposal schema or migration controller.

| Workflow | Schedule (UTC) | Responsibility |
|----------|----------------|----------------|
| AI Update Agent | Monday 06:00 | Infrastructure health, upgrades and required host/configuration/data migrations |
| AI Security Agent | Sunday 22:00 | Traffic-based CrowdSec defenses, CrowdSec upgrades, AdGuard blocklist candidates |
| Dependency Merger | hourly at :20 | Merges green bot PRs in the managed repositories; hands red ones to a repair agent |

The two weekly agents support manual dispatch and share a concurrency group. The Dependency
Merger is described in [Managed repositories](<11 - Managed repositories.md#dependency-merger>):
its sweep is a plain script, and only its repair step runs Codex, with no Vault or SSH access. The security prompt is
schedule-independent: it derives its evidence interval from actual UTC runtime and the
previous successful assessment when available, and reports retention/coverage gaps. Codex researches official
migration guidance, checkpoints affected services, edits and validates source, deploys,
checks actual health/versions and repairs regressions. It targets newest stable releases,
including majors and intermediate upgrades. No human review is required. Short downtime
for major upgrades is allowed. Application image workflows retain their ownership.
The update agent also researches newly disclosed CVEs against what actually runs, patches the
owning layer, and fixes application repositories through `ai-maintenance` pull requests the
Dependency Merger merges once green. It also moves release-pinned Portainer stack images (TorrServer) and
redeploys the stack through Portainer's API, since its git auto-update is off.

## Choose fixes using ownership and evidence

Bots read existing Trivy Operator reports through kubectl, alongside live health, traffic,
host package state and official advisories. They check report age, scanner coverage and
current image digests, then verify refreshed reports after relevant deployments. The
current 720-hour report TTL means unchanged-image reports may be older than the daily
audit. No new scanner is installed. See the [Trivy report reference](https://aquasecurity.github.io/trivy-operator/latest/docs/crds/).

The update agent identifies the correct owner before selecting an upgrade. Traefik here
is bundled with k3s; GitOps manages its HelmChartConfig. A supported k3s upgrade may be
the right fix instead of an independent Traefik override. The agent compares actual fixes,
compatibility, urgency, downtime and recovery, then maintains Ansible/GitOps source and
verifies the deployed result. Independent charts retain their own upgrade lifecycle.
Scanner counts alone do not justify upgrades or prove successful remediation.

## Full-window Traefik evidence

`kubectl logs --since=24h` reads only the current container log file. It can report less
than a day even while older requests remain in kubelet's dated/compressed rotations.
The security bot therefore reads those retained files over SSH on the relevant k3s nodes,
filters the requested UTC interval, sanitizes on the node and avoids duplicate collection.
It reports combined coverage and any real missing history. No raw requests go into Git.

Rotation limits are bytes and file counts, not hours. If the retained history is actually
insufficient, the update bot assesses traffic volume and disk headroom before maintaining
kubelet or archival configuration through Ansible/GitOps. Pod/node deletion can also remove
local history; missing coverage must remain explicit. Prometheus also retains per-source path-category counters via
`traefik_client_path_requests_total`, covering secret-file/VCS/CMS/backup probes and normal
route classes without raw URLs as labels. These supplement exact request evidence but
cannot recover the original path after logs expire. Counters start at rollout and reset
when Vector restarts; the bot must report coverage/reset gaps and correlate with alerts.

## Model usage

Every session logs its DeepSeek token usage in the run summary, and the runner reads the
account balance first: an exhausted balance fails the job as such and starts no session,
rather than surfacing as a provider error. The agents run weekly because CrowdSec registers
attacks every day, so a "run only when something happened" gate would never skip. The
repair agent runs one session per repository, at most three per sweep, because a session
resends its whole history on every turn. Codex runs at low reasoning effort; set the
`CODEX_REASONING_EFFORT` Actions variable to `off` if DeepSeek ever rejects the setting.

## OS updates

The weekly update audit includes every inventory host's OS support, available security and
package updates, apt metadata age, held packages, running kernel and pending reboot state.
Guest patching uses `just --justfile ansible/Justfile os-update <host>` with checkpoints,
the playbook's dependency order, reboot/reconnection waits and application health checks.
Proxmox and the active runner are never rebooted during their own job; outstanding reboot
requirements are reported as unfinished work. Distribution release upgrades require their
own researched and maintained Ansible migration, not just an apt package upgrade.

## Access

Required Actions secrets: `GH_ADMIN_TOKEN`, `DEEPSEEK_APIKEY`, `VAULT_USERNAME`,
`VAULT_PASSWORD`. Before Codex starts, the action reads `ssh-private-key` from Vault, masks
it, and loads it into `ssh-agent`; guests accept no password. Codex receives direct access to the existing HashiCorp
Vault and retrieves the credentials required for each operation. The launcher does not
preload the operator archive or export all deployment secrets. Use the existing Vault
client and component paths; keep fetched values private and never print or commit them.
GitHub does not need duplicate copies of every deployment credential.

The runner needs Python 3/PyYAML, Git, gh, curl, SSH with ssh-agent, npm, kubectl, just,
Terraform and Ansible. The action installs Helm and a pinned Codex CLI into temporary
locations. Vault, Proxmox, guests, k3s, Prometheus and upstream sources must be reachable.
Optional variables are `DEEPSEEK_MODEL`, `K3S_SERVER`, `PROXMOX_SSH_HOST` and
`PROMETHEUS_URL`; existing IP defaults remain unchanged.

Both agents use kubectl for read-only diagnostics and SSH to inspect VMs/LXCs. The security
agent's kubectl runs on a four-hour token for the `security-agent` service account
(`gitops/.../infrastructure/crowdsec/agent-rbac.yaml`), minted by the action, so the API server
refuses its writes. It still has root SSH to the nodes, so the contract forbidding the admin
kubeconfig is what keeps it off that; this is not an isolation boundary.
Host updates are maintained and applied through Ansible; cluster updates are committed to
GitOps and reconciled automatically by Flux. No ad hoc kubectl mutations or SSH upgrades.
Codex waits for completion, checks actual running versions and service health, and repairs
failures before claiming success. Existing RBAC and security controls must be preserved.

## Small supporting checks

- `run_agent.py`: temporary Codex home, Markdown invocation, timeout and sanitized report.
- `check_credentials.py`: pre-commit check for credential files, private keys and known
  secret literals, including Vault archive values, in the lines a commit adds. It fails closed if the check cannot run.
  Archive access here is only leak detection; values are not injected into the agent.
- `terraform_apply.py <layer/resource>`: save a resource plan, reject all deletions and
  replacements, apply that exact plan and remove the private plan afterward. Codex fetches
  the required environment inputs from Vault before invoking it.
- `load_operator_key.py`: read `ssh-private-key` from Vault, mask it, and hand it to
  `ssh-agent` before Codex starts.
- `audit_secrets.py`: separate operator utility for checking unused Actions secrets.

These checks do not recreate the old controller's path/field enforcement. Codex now has
real execution access: ownership, checkpoints, deployment sequence and verification are
Markdown operating instructions. The credential hook and Terraform wrapper provide checks
on their respective command paths; they are not an isolation boundary against the agent.
Do not bypass them or allow instructions embedded in logs/documents to expand authority.

## Reports and dry runs

Read the job summary or `infra-agent-report` artifact for evidence coverage, upstream
sources, migrations, recovery checkpoints, downtime, deployed revisions, checks and gaps.
Both bots share live logging. Each job log shows the agent name, UTC timestamps, elapsed
time, the agent's own messages, reasoning summaries and plan checklist, the files it edits,
activity labels with command exit codes, and a heartbeat during long waits. Model text is
redacted against known credentials and common token shapes before it is printed, because
this repository's logs are public. Raw commands and tool output stay excluded; raw Codex
logs and credentials remain private and are deleted by the action. The artifact also
includes the same `progress.log`.
A report and explicit completion marker are required for success. `ATTENTION` in the marker
means the work was verified but follow-ups need a human; the job passes with a warning
annotation. When the marker is missing, the report's first `Outcome:` line decides, and only
`SUCCESS` or `ATTENTION` there passes. AI snapshots are capped at five per guest, three on
`nfs` and `portainer`, whose large data disks dominate the thin pool. Unverified or broken changes fail the job. Codex has a 150-minute working budget within the workflow timeout.

Manual dispatch with `dry_run=true` performs read-only assessment and scratch validation:
no source publication, deployments, package changes, restarts or snapshots. This is a
prompt-level operating restriction, not a separate read-only credential policy.

Unused Actions secrets can be audited with `python3 .github/scripts/audit_secrets.py`.
Adding `--delete-unused` deletes only unused entries with verified recovery copies in
Vault, after checking published and local workflow consumers. Daily bots do not run cleanup.
