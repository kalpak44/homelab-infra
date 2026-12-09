data "cloudflare_zone" "this" {
  name = "kewbi.ai"
}

# Enabling routing makes Cloudflare create the zone's MX records and its first SPF record,
# which mailjet.tf adopts.
resource "cloudflare_email_routing_settings" "this" {
  zone_id = data.cloudflare_zone.this.id
  enabled = true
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
  name     = "${each.key}@kewbi.ai → ${each.value}"
  enabled  = true
  priority = 1

  matcher {
    type  = "literal"
    field = "to"
    value = "${each.key}@kewbi.ai"
  }

  action {
    type  = "forward"
    value = [each.value]
  }

  depends_on = [cloudflare_email_routing_settings.this]
}
