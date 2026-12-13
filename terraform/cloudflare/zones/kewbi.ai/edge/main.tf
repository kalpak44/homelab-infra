data "cloudflare_zone" "this" {
  filter = {
    name = "kewbi.ai"
  }
}
