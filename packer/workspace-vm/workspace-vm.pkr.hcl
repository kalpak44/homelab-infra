# The OS every workspaced-ai VM boots from: Ubuntu with Docker installed and SSH masked,
# saved as a Hetzner snapshot in the VMs' own project. The VM manager is to pick the newest
# snapshot labelled image=workspace-vm.

packer {
  required_plugins {
    hcloud = {
      source  = "github.com/hetznercloud/hcloud"
      version = "= 1.8.2"
    }
  }
}

variable "hcloud_token" {
  type      = string
  sensitive = true
}

# Where the VMs run; a snapshot built elsewhere would be copied across on every create.
variable "location" {
  type    = string
  default = "nbg1"
}

variable "supervisor_image" {
  type        = string
  description = "Supervisor image pinned by digest, including the native watchdog bootstrap"
  default     = "ghcr.io/kalpak44/workspaced-ai-supervisor@sha256:1af4a0153eadd1317b19776e5ef342d985ec812c92d10bb14a9177fd83bd91e0"
  validation {
    condition     = can(regex("^ghcr[.]io/kalpak44/workspaced-ai-supervisor@sha256:[a-f0-9]{64}$", var.supervisor_image))
    error_message = "Use the immutable ghcr.io/kalpak44/workspaced-ai-supervisor@sha256:<digest> reference."
  }
}

locals {
  stamp = formatdate("YYYYMMDD-hhmm", timestamp())
}

source "hcloud" "workspace_vm" {
  token       = var.hcloud_token
  image       = "ubuntu-24.04"
  location    = var.location
  server_type = "cx23"
  server_name = "packer-workspace-vm-${local.stamp}"
  # Not managed-by=workspaced-ai-vm-manager, so the VM manager never adopts the build server
  # into its inventory.
  server_labels = {
    managed-by = "packer"
  }
  ssh_username  = "root"
  snapshot_name = "workspace-vm-${local.stamp}"
  # firewall=host tells the VM manager these VMs filter inbound traffic themselves, so it
  # puts them behind the shared Cloud Firewall instead of making one per VM.
  snapshot_labels = {
    image    = "workspace-vm"
    built-at = local.stamp
    firewall = "host"
  }
}

build {
  sources = ["source.hcloud.workspace_vm"]

  provisioner "shell" {
    script           = "${path.root}/setup.sh"
    environment_vars = ["SUPERVISOR_IMAGE=${var.supervisor_image}"]
  }
}
