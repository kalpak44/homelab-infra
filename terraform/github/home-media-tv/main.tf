locals {
  repository = "home-media-tv"
}

# No import block: this repo is created here, unlike the adopted ones under
# terraform/github/. Once it exists the create is a no-op and apply stays idempotent.
resource "github_repository" "this" {
  name       = local.repository
  visibility = "public"

  description = "Serves media files from the home server to the TV: a media server and its TV client"
  topics      = ["android-tv", "media-server", "self-hosted", "homelab"]

  has_issues   = true
  has_wiki     = false
  has_projects = false

  # Squash-only keeps the merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # An uninitialized repo has no default branch, so the first clone fails. Applies only
  # at creation.
  auto_init = true

  # `just destroy github home-media-tv` archives the repo — it never deletes it.
  archive_on_destroy = true
}
