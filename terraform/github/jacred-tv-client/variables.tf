variable "github_owner" {
  description = "GitHub user or org that owns the repository"
  type        = string
  default     = "kalpak44"
}

variable "github_token" {
  description = "GitHub PAT with repo + workflow scope (Administration, Contents, Secrets, Dependabot secrets, Variables, Workflows: write)"
  type        = string
  sensitive   = true
}

variable "android_keystore_base64" {
  description = "Base64 of the release keystore, published to the repo as the ANDROID_KEYSTORE_BASE64 secret"
  type        = string
  sensitive   = true
  default     = ""
}
