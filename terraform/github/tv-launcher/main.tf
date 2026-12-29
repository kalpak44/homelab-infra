locals {
  repository       = "tv-launcher"
  default_branch   = "main"
  publish_workflow = ".github/workflows/publish.yml"
  dependabot_file  = ".github/dependabot.yml"
}

# No import block: this repo is created here, unlike the adopted ones under
# terraform/github/. Once it exists the create is a no-op and apply stays idempotent.
resource "github_repository" "this" {
  name       = local.repository
  visibility = "public"

  description = "A TV home screen for the browser: app dock, waiting screen, IPTV with guide and a media browser, managed from a phone"
  topics      = ["webos", "smart-tv", "launcher", "iptv", "self-hosted", "homelab", "go"]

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

  # `just destroy github tv-launcher` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# The merger gates on this workflow and dispatches it for a PR with no runs. publish.yml
# is the repo's single pipeline and pushes the image only from main.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "publish.yml"
}

resource "github_repository_file" "publish_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.publish_workflow
  content             = file("${path.module}/workflows/publish.yml")
  commit_message      = "chore: sync image publish workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true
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
