data "cloudflare_zone" "this" {
  filter = {
    name = "pavel-usanli.online"
  }
}

import {
  to = cloudflare_email_routing_settings.this
  id = data.cloudflare_zone.this.id
}

resource "cloudflare_email_routing_settings" "this" {
  zone_id = data.cloudflare_zone.this.id
}

import {
  to = cloudflare_email_routing_address.destination
  id = "${data.cloudflare_zone.this.account.id}/e1953b7f726c41e0930297bb5520aca3"
}

resource "cloudflare_email_routing_address" "destination" {
  account_id = data.cloudflare_zone.this.account.id
  email      = "pavel.usanli@gmail.com"
}

import {
  to = cloudflare_email_routing_address.epavlov
  id = "${data.cloudflare_zone.this.account.id}/0190a54c3364474c9fbe5ad81cd6c76e"
}

# Forwarded to from epavlov@workspaced.online and epavlov@kewbi.ai; Cloudflare forwards nothing until the
# owner clicks the verification link it mails here.
resource "cloudflare_email_routing_address" "epavlov" {
  account_id = data.cloudflare_zone.this.account.id
  email      = "epavlov.bg@gmail.com"
}

resource "cloudflare_email_routing_rule" "alias" {
  zone_id  = data.cloudflare_zone.this.id
  name     = "contact@pavel-usanli.online → pavel.usanli@gmail.com"
  enabled  = true
  priority = 1

  matchers = [{
    type  = "literal"
    field = "to"
    value = "contact@pavel-usanli.online"
  }]

  actions = [{
    type  = "forward"
    value = ["pavel.usanli@gmail.com"]
  }]

  depends_on = [
    cloudflare_email_routing_settings.this,
    cloudflare_email_routing_address.destination,
  ]
}
