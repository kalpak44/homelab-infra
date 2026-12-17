locals {
  repository       = "noco-google-connector-web-page"
  default_branch   = "main"
  publish_workflow = ".github/workflows/publish.yml"
}

# The repo already exists — adopt it instead of creating it. The import block is a no-op
# once the resource is in state, so `terraform apply` stays idempotent from a cold start.
import {
  to = github_repository.this
  id = local.repository
}

resource "github_repository" "this" {
  name       = local.repository
  visibility = "public"

  # Kept as-is on the live repo — listed explicitly so Terraform doesn't blank them.
  description = "Public web page for the NocoBase Google connector: the privacy policy and terms of service Google OAuth verification requires."

  has_issues   = true
  has_wiki     = true
  has_projects = true

  # Squash-only keeps the auto-merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # `just destroy github noco-google-connector-web-page` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# The repo's own CI. publish.yml runs on pull_request and also has a workflow_dispatch
# trigger, which is what the merger needs to start it on a PR that has no check runs.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "publish.yml"
}

# --- The workflows --------------------------------------------------------------------

# publish.yml deploys site/public here; no cluster or DNS record serves the site.
resource "github_repository_pages" "this" {
  repository = github_repository.this.name
  build_type = "workflow"
}

resource "github_repository_file" "publish_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.publish_workflow
  content             = file("${path.module}/workflows/publish.yml")
  commit_message      = "chore: sync publish workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true

  depends_on = [github_repository_pages.this]
}
