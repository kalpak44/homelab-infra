locals {
  repository       = "trap-bears"
  default_branch   = "main"
  publish_workflow = ".github/workflows/publish.yml"
  dependabot_file  = ".github/dependabot.yml"
}

# The repo already exists — adopt it instead of creating it. The import block is a no-op
# once the resource is in state, so `terraform apply` stays idempotent from a cold start.
import {
  to = github_repository.this
  id = local.repository
}

resource "github_repository" "this" {
  name        = local.repository
  visibility  = "public"
  description = "Мишки-ловушки: a browser party game for 2-4 players on phones"

  has_issues   = true
  has_wiki     = false
  has_projects = false

  # Squash-only keeps the merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # `just destroy github trap-bears` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# The merger gates on this workflow and dispatches it for a PR that has no runs.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "publish.yml"
}

# --- Cluster deploy trigger ---------------------------------------------------------
# publish.yml's deploy job dispatches gitops-bump-images here, which the job's own
# GITHUB_TOKEN cannot do in another repository.
resource "github_actions_secret" "homelab_dispatch" {
  repository  = github_repository.this.name
  secret_name = "GH_ADMIN_TOKEN"
  value       = var.github_token
}

# --- Generated files ----------------------------------------------------------------
# A content change here pushes a commit that starts publish.yml, so editing the workflow
# runs a full build and rollout.

resource "github_repository_file" "publish_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.publish_workflow
  content             = file("${path.module}/workflows/publish.yml")
  commit_message      = "chore: sync build workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true

  # The first run reads GH_ADMIN_TOKEN, so the secret must exist before the file lands.
  depends_on = [github_actions_secret.homelab_dispatch]
}

resource "github_repository_file" "dependabot" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.dependabot_file
  content             = file("${path.module}/dependabot.yml")
  commit_message      = "chore: sync dependabot config from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true
}
