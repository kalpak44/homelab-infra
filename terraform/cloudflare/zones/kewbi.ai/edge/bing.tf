# Bing Webmaster Tools ownership proof; removing it unverifies the site there.
# DNS-only, because a proxied record answers with edge IPs instead of the CNAME Bing checks.
resource "cloudflare_dns_record" "bing_site_verification" {
  zone_id = data.cloudflare_zone.this.id
  name    = "3376b0637ab6eabe9aac6d706b68f78e"
  type    = "CNAME"
  content = "verify.bing.com"
  proxied = false
  ttl     = 3600
}

moved {
  from = cloudflare_record.bing_site_verification
  to   = cloudflare_dns_record.bing_site_verification
}
