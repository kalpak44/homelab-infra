# Install kubectl

Install the official kubectl binary for the cluster minor.

Prerequisites: 05-packages. Match K8S_MINOR to the cluster.

The component downloads the stable patch release from `dl.k8s.io`, verifies it against the
published SHA-256 checksum and installs it at `/usr/local/bin/kubectl`. It also removes the
legacy Kubernetes APT source so package metadata updates do not depend on `pkgs.k8s.io`.

From this directory:

```bash
# Edit .env; recreate it from .env.example if missing.
just apply
# For a host without the operator key yet:
just apply --ask-pass
```

The command loads only this directory’s `.env`. It does not read the root `.env`.

| Input | Purpose |
|-------|---------|
| `TARGET_HOST` | SSH target address. |
| `TARGET_USER` | SSH login user. |
| `TARGET_PASSWORD` | SSH/sudo password; only for a host without the operator key yet. |
| `SSH_PRIVATE_KEY` | Base64 operator key, from this `.env` or your shell; used when set. |
| `K8S_MINOR` | Ansible variable `k8s_minor`. Default: `v1.37`. |

[Ansible stages](../../README.md) · [Setup guide](<../../../docs/1 - Bootstrap.md>)
