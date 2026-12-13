data "cloudflare_zone" "this" {
  filter = {
    name = "workspaced.online"
  }
}

import {
  to = cloudflare_email_routing_settings.this
  id = data.cloudflare_zone.this.id
}

# Enabling routing made Cloudflare create the zone's MX records and its first SPF record,
# which mailjet.tf has since adopted. v5 exposes the enabled state as read-only.
resource "cloudflare_email_routing_settings" "this" {
  zone_id = data.cloudflare_zone.this.id
}

# Destinations are account-level addresses, verified and managed in
# zones/pavel-usanli.online/email; declaring one here too would put it in two states.
resource "cloudflare_email_routing_rule" "forward" {
  for_each = {
    contact        = "pavel.usanli@gmail.com"
    sales          = "pavel.usanli@gmail.com"
    support        = "pavel.usanli@gmail.com"
    investor       = "pavel.usanli@gmail.com"
    "pavel.usanli" = "pavel.usanli@gmail.com"
    billing        = "pavel.usanli@gmail.com"
    epavlov        = "epavlov.bg@gmail.com"
  }

  zone_id  = data.cloudflare_zone.this.id
  name     = "${each.key}@workspaced.online → ${each.value}"
  enabled  = true
  priority = 1

  matchers = [{
    type  = "literal"
    field = "to"
    value = "${each.key}@workspaced.online"
  }]

  actions = [{
    type  = "forward"
    value = [each.value]
  }]

  depends_on = [cloudflare_email_routing_settings.this]
}

# The sales rule predates the map; moving it keeps its rule id instead of recreating it.
moved {
  from = cloudflare_email_routing_rule.sales
  to   = cloudflare_email_routing_rule.forward["sales"]
}
