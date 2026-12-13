# Cloudflare for SaaS — serving hostnames on domains we do not host.
#
# A customer CNAMEs their hostname at us. It resolves to our edge IPs but the
# handshake arrives with *their* SNI, which the edge has no zone to match it
# against and rejects outright (1016) — a plain CNAME is not enough on its own.
# A custom hostname registers that SNI against our zone and issues a DV
# certificate for it, after which the request is routed to the fallback origin
# with the Host header left untouched.
#
# Untouched is the operative word: cloudflared matches ingress on Host, so every
# entry in saas_customers also needs an ingress rule, which is why main.tf folds
# this map into ingress_overrides. Skip that and the handshake succeeds and the
# request lands on the catch-all 404 — indistinguishable from a DNS mistake.

locals {
  # key = the customer's hostname, value = the origin it should reach. One line
  # per customer is the whole entry — it yields the custom hostname here and the
  # tunnel ingress rule in main.tf, because both are generated from this map.
  #
  #   "app.customer.com" = "http://192.168.1.5:80"
  #
  # The scaffolding below stays in place while this is empty, so onboarding the
  # next customer really is one line plus an apply.
  saas_customers = {
    "ownai.deepcraftstudio.com" = "http://192.168.1.5:80"
  }

  saas_fallback_origin = "saas.pavel-usanli.online"
}


# Cloudflare rejects a fallback origin whose record does not exist yet, and it
# has no reference to the record to infer the ordering from.
resource "cloudflare_custom_hostname_fallback_origin" "this" {
  zone_id = data.cloudflare_zone.this.id
  origin  = local.saas_fallback_origin

  depends_on = [cloudflare_dns_record.saas_fallback]
}

import {
  to = cloudflare_custom_hostname.customer["ownai.deepcraftstudio.com"]
  id = "${data.cloudflare_zone.this.id}/bbc466e6-abb0-428b-b7e4-f3fefb8b0a96"
}

resource "cloudflare_custom_hostname" "customer" {
  for_each = local.saas_customers

  zone_id  = data.cloudflare_zone.this.id
  hostname = each.key



  depends_on = [cloudflare_custom_hostname_fallback_origin.this]
  ssl = {
    method        = "txt"
    type          = "dv"
    bundle_method = "ubiquitous"
    settings = {
      min_tls_version = "1.2"
    }
  }
}

# Every custom hostname routes here. It is a record of its own rather than a
# hostname that also serves traffic: the fallback origin is an edge routing
# target, and conflating the two makes an origin outage and a broken SaaS path
# look identical. It is deliberately left out of all_hostnames, so hitting it
# directly gets the catch-all 404 instead of quietly becoming a public entrance.
resource "cloudflare_dns_record" "saas_fallback" {
  zone_id = data.cloudflare_zone.this.id
  name    = "saas.pavel-usanli.online"
  content = local.tunnel_cname
  type    = "CNAME"
  proxied = true
  ttl     = 1
}

moved {
  from = cloudflare_record.saas_fallback
  to   = cloudflare_dns_record.saas_fallback
}

data "cloudflare_custom_hostname" "customer" {
  for_each = local.saas_customers

  zone_id            = data.cloudflare_zone.this.id
  custom_hostname_id = cloudflare_custom_hostname.customer[each.key].id
}
