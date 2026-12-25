# Register the kewbi runner

A second runner on the runner VM for the private `kalpak44/kewbi` repository, whose hosted
Actions minutes run out. It runs as its own user with rootless Docker, so its jobs cannot
read the homelab runner's credentials. Also installs Maven and a daily Docker prune.

Prerequisites: 01-vm and 02-disk at their default size, 03-filesystem, 05-packages.

From this directory:

```bash
# Edit .env; recreate it from .env.example if missing.
just apply
```

The command loads only this directory’s `.env`. It does not read the root `.env`.

| Input | Purpose |
|-------|---------|
| `TARGET_HOST` | SSH target address. |
| `TARGET_USER` | SSH login user. |
| `TARGET_PASSWORD` | SSH/sudo password; only for a host without the operator key yet. |
| `SSH_PRIVATE_KEY` | Base64 operator key, from this `.env` or your shell; used when set. |
| `RUNNER_VERSION` | Ansible variable `runner_version`. Default: `2.338.2`. |
| `RUNNER_USER` | Ansible variable `runner_user`. Default: `kewbi-runner`. |
| `RUNNER_LABELS` | Ansible variable `runner_labels`; the label publish.yml selects. Default: `kewbi`. |
| `GITHUB_TOKEN` | Ansible variable `github_token`. Default: `GH_ADMIN_TOKEN` from your shell. |
| `GITHUB_REPO` | Ansible variable `github_repo`. Default: `kalpak44/kewbi`. |

[Ansible stages](../../README.md) · [Setup guide](<../../../docs/1 - Bootstrap.md>)
