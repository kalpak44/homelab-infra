data "cloudflare_zone" "this" {
  filter = {
    name = "pavel-usanli.online"
  }
}

# Second public zone on the same tunnel.
data "cloudflare_zone" "kewbi" {
  filter = {
    name = "kewbi.ai"
  }
}

resource "random_bytes" "tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id    = data.cloudflare_zone.this.account.id
  name          = "k3s"
  tunnel_secret = random_bytes.tunnel_secret.base64
}

locals {
  # key = record name, value = hostname for ingress rule
  public_k3s_apps = {
    "pavel-usanli.online" = "pavel-usanli.online"
    "www"                 = "www.pavel-usanli.online"
    "planner"             = "planner.pavel-usanli.online"
    "bunker"              = "bunker.pavel-usanli.online"
    "mite-assistant"      = "mite-assistant.pavel-usanli.online"
  }

  # agent is where every workspace VM's supervisor connects. Workspaces publish their own
  # ports on their VM's address, so no workspace name passes through here. www reaches the
  # public site only to be redirected to the apex.
  kewbi_apps = {
    "kewbi.ai" = "kewbi.ai"
    "www"      = "www.kewbi.ai"
    "app"      = "app.kewbi.ai"
    "agent"    = "agent.kewbi.ai"
  }

  # Ingress rules are keyed by hostname, not record name, so "www" existing in
  # both zones doesn't collide. Cloudflare-for-SaaS hostnames belong here too:
  # we hold no DNS record for them, but the tunnel still has to recognise the
  # Host header they arrive with. See saas.tf.
  all_hostnames = toset(concat(
    values(local.public_k3s_apps),
    values(local.kewbi_apps),
    keys(local.saas_customers),
  ))

  # Every hostname reaches Traefik in k3s unless it appears in ingress_overrides.
  # An override sends one hostname straight at a box on the LAN instead, which
  # also means it bypasses Traefik — so no cert-manager, and no CrowdSec.
  traefik_origin = "https://192.168.1.120"

  # Currently only the SaaS customers, which reach nginx on nocobase-lxc over
  # plain HTTP: Cloudflare terminates TLS at the edge and cloudflared crosses
  # the LAN, so that box needs no certificate and never listens on 443.
  ingress_overrides = local.saas_customers

  ingress_services = {
    for h in local.all_hostnames : h => lookup(local.ingress_overrides, h, local.traefik_origin)
  }

  tunnel_cname = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_config.homelab
  id = "${data.cloudflare_zone.this.account.id}/fff3836a-b8d8-42bb-aff4-945f5508e31e"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = data.cloudflare_zone.this.account.id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id

  config = {
    # Every hostname reaches Traefik in k3s unless it appears in
    # ingress_overrides. The catch-all is required by Cloudflare.
    ingress = concat(
      [for hostname, service in local.ingress_services : {
        hostname = hostname
        service  = service
        origin_request = {
          no_tls_verify = true
        }
      }],
      [{ service = "http_status:404" }],
    )
  }
}
resource "cloudflare_dns_record" "public" {
  for_each = local.public_k3s_apps

  zone_id = data.cloudflare_zone.this.id
  name    = each.key
  content = local.tunnel_cname
  type    = "CNAME"
  proxied = true
  ttl     = 1
}

moved {
  from = cloudflare_record.public
  to   = cloudflare_dns_record.public
}

# The VM manager writes <vm id>.vm.workspaced.online records at runtime; declaring anything
# under `vm` here would make every apply fight it.
resource "cloudflare_dns_record" "kewbi" {
  for_each = local.kewbi_apps

  zone_id = data.cloudflare_zone.kewbi.id
  name    = each.key
  content = local.tunnel_cname
  type    = "CNAME"
  proxied = true
  ttl     = 1
}

moved {
  from = cloudflare_record.kewbi
  to   = cloudflare_dns_record.kewbi
}
