data "cloudflare_zone" "this" {
  filter = {
    name = "workspaced.online"
  }
}
