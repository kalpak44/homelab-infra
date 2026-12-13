output "tunnel_token" {
  description = "Token passed to cloudflared on mihal-lxc via TUNNEL_TOKEN env var or service install"
  value = base64encode(jsonencode({
    a = local.account_id
    t = cloudflare_zero_trust_tunnel_cloudflared.mihal.id
    s = random_bytes.tunnel_secret.base64
  }))
  sensitive = true
}
