# Custom hostnames (tunnels/homelab/saas.tf) inherit these, which cuts both ways.
import {
  to = cloudflare_zone_setting.this_always_use_https
  id = "${data.cloudflare_zone.this.id}/always_use_https"
}

resource "cloudflare_zone_setting" "this_always_use_https" {
  zone_id    = data.cloudflare_zone.this.id
  setting_id = "always_use_https"
  value      = "on"
}

import {
  to = cloudflare_zone_setting.this_hotlink_protection
  id = "${data.cloudflare_zone.this.id}/hotlink_protection"
}

resource "cloudflare_zone_setting" "this_hotlink_protection" {
  zone_id    = data.cloudflare_zone.this.id
  setting_id = "hotlink_protection"
  value      = "off"
}
