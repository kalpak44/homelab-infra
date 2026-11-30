# Without a policy, anyone can send as contact@, sales@ or support@ and receivers have no
# rule to reject it by. SPF and DKIM are in mailjet.tf.
# Quarantine rather than reject: Mailjet aligns on DKIM alone, so a broken signature
# should reach the spam folder, not bounce.
resource "cloudflare_record" "dmarc" {
  zone_id = data.cloudflare_zone.this.id
  name    = "_dmarc"
  type    = "TXT"
  content = "\"v=DMARC1; p=quarantine; rua=mailto:support@workspaced.online\""
}
