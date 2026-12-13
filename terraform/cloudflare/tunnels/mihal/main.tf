# ─── Dedicated WARP tunnel to mihal-lxc ───────────────────────────────────────
#
# A separate Cloudflare Tunnel from the k3s/homelab one in tunnels/homelab,
# with its own connector (cloudflared runs on mihal-lxc itself, not on
# cloudflared-lxc). Revoking or destroying this dir cannot touch nocobase-lxc's
# WARP path or the public hostnames, and vice versa.
#
# A route and the account's split-tunnel carve-out are still account-wide, not
# per-tunnel — tunnels/homelab/warp.tf carves out 192.168.1.9/32 for exactly
# that reason. What makes this genuinely isolated from nocobase-lxc's access is
# the device profile below, not the tunnel.
#
# Enrollment is identity-based (the account's built-in Cloudflare login, email
# + password), not a service token: the Windows Cloudflare One Client's service-
# token enrollment never completed its own internal handoff back to Cloudflare
# even with a correctly-configured mdm.xml and a verified-working Access policy
# (confirmed by curl'ing the same endpoint directly with the token headers,
# which got a 302 while the client's own request still 403'd) — a client-side
# issue this repo cannot fix. Identity login is the well-trodden path instead.

data "cloudflare_zone" "this" {
  filter = {
    name = "pavel-usanli.online"
  }
}

locals {
  account_id = data.cloudflare_zone.this.account.id
}

resource "random_bytes" "tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "mihal" {
  account_id    = local.account_id
  name          = "mihal-lxc"
  tunnel_secret = random_bytes.tunnel_secret.base64
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_config.mihal
  id = "${local.account_id}/3c9d4b08-58f4-4a34-a554-0eebb1349070"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "mihal" {
  account_id = local.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.mihal.id

  config = {
    # Catch-all required by Cloudflare; this tunnel carries no public ingress.
    ingress = [{ service = "http_status:404" }]
  }
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_route.mihal
  id = "${local.account_id}/2e62a3b3-b91f-4a05-a6fa-428261c722b9"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_route" "mihal" {
  account_id = local.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.mihal.id
  network    = "192.168.1.9/32"
  comment    = "mihal-lxc — its own tunnel and route"
}

# The account's built-in "Cloudflare" identity provider (restricted to account
# members) already exists — enrollment logs in with the same email/password
# used for the Cloudflare dashboard, so no separate identity provider is set
# up here.

# Non-default device profile, matched to the one account member who enrolls
# for mihal-lxc access. "include" mode, not "exclude": this profile's only
# entry IS its entire routing table, so matching devices send every other
# destination direct to the internet instead of through a Cloudflare tunnel.
import {
  to = cloudflare_zero_trust_device_custom_profile.mihal
  id = "${local.account_id}/79d0cd97-0925-4079-86f1-9d3239566e40"
}

resource "cloudflare_zero_trust_device_custom_profile" "mihal" {
  account_id  = local.account_id
  name        = "mihal-lxc"
  description = "Devices enrolled by kalpakus@gmail.com for mihal-lxc access"
  precedence  = 10
  enabled     = true
  match       = "identity.email == \"kalpakus@gmail.com\""
  include = [{
    address     = "192.168.1.9/32"
    description = "mihal-lxc"
  }]
}
