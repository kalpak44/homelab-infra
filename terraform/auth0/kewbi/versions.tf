terraform {
  required_version = ">= 1.7"

  required_providers {
    auth0 = {
      source  = "auth0/auth0"
      version = "1.64.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
  }
}
