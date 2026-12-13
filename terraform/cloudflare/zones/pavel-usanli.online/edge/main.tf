data "cloudflare_zone" "this" {
  filter = {
    name = "pavel-usanli.online"
  }
}
