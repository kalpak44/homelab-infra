data "cloudflare_zone" "this" {
  filter = {
    name = "pavel-usanli.online"
  }
}

# LAN-only names, resolved by AdGuard from these unproxied records. key = the label before
# .internal, value = the host's LAN address; 192.168.1.121 is Traefik's MetalLB address.
locals {
  internal_records = {
    "acestream"     = "192.168.1.7"
    "adguard"       = "192.168.1.2"
    "bears"         = "192.168.1.121"
    "cloudflared"   = "192.168.1.10"
    "crowdsec"      = "192.168.1.121"
    "github-runner" = "192.168.1.101"
    "grafana"       = "192.168.1.12"
    "headlamp"      = "192.168.1.121"
    "home"          = "192.168.1.121"
    "k3s-1"         = "192.168.1.110"
    "k3s-2"         = "192.168.1.111"
    "mihal"         = "192.168.1.9"
    "nfs"           = "192.168.1.108"
    "nocobase"      = "192.168.1.5"
    "pgadmin"       = "192.168.1.4"
    "portainer"     = "192.168.1.7"
    "postgres"      = "192.168.1.4"
    "prometheus"    = "192.168.1.11"
    "proxmox"       = "192.168.1.50"
    "rustfs"        = "192.168.1.13"
    "songradar"     = "192.168.1.121"
    "traefik"       = "192.168.1.121"
    "vault"         = "192.168.1.3"
  }
}

resource "cloudflare_dns_record" "internal" {
  for_each = local.internal_records

  zone_id = data.cloudflare_zone.this.id
  name    = "${each.key}.internal"
  content = each.value
  type    = "A"
  proxied = false
  ttl     = 1
}

# LAN-only names directly under the zone, for hosts whose own Traefik serves them.
# key = the label before .pavel-usanli.online, value = the host's LAN address.
locals {
  lan_records = {
    "acestream"   = "192.168.1.7"
    "couchtube"   = "192.168.1.7"
    "filebrowser" = "192.168.1.7"
    "lampa"       = "192.168.1.7"
    "launcher"    = "192.168.1.7"
    "qbittorrent" = "192.168.1.7"
    "torrserver"  = "192.168.1.7"
  }
}

resource "cloudflare_dns_record" "lan" {
  for_each = local.lan_records

  zone_id = data.cloudflare_zone.this.id
  name    = each.key
  content = each.value
  type    = "A"
  proxied = false
  ttl     = 1
}

moved {
  from = cloudflare_record.internal
  to   = cloudflare_dns_record.internal
}
