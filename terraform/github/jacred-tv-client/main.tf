locals {
  repository       = "jacred-tv-client"
  default_branch   = "main"
  release_workflow = ".github/workflows/release.yml"
  dependabot_file  = ".github/dependabot.yml"
}

# No import block: this repo is created here, unlike the adopted ones under
# terraform/github/. Once it exists the create is a no-op and apply stays idempotent.
resource "github_repository" "this" {
  name       = local.repository
  visibility = "public"

  description = "Android TV client for the jac.red torrent index, with a Matrix server as its backend"
  topics      = ["android-tv", "android", "java", "jacred", "matrix"]

  has_issues   = true
  has_wiki     = false
  has_projects = false

  # Squash-only keeps the auto-merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # Gives the repo a main branch to push the app onto; an uninitialized repo has no
  # default branch at all, so the first clone fails. Both only apply at creation.
  auto_init          = true
  gitignore_template = "Android"

  # `just destroy github jacred-tv-client` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# --- Release signing ----------------------------------------------------------------
# Android only replaces an installed app when the new APK carries the same signature, so
# the key has to outlive any one CI run. release.yml used to generate one per run, which
# meant no release could ever update another. The keystore password and alias are in
# release.yml in the clear on purpose: the file is the credential, and a password stored
# beside it in the same secret store protects nothing.
#
# `count` guards the value rather than the resource: an apply with the variable unset
# would otherwise replace the stored keystore with an empty string, and the next release
# would fail at a signing step nobody was looking at.
resource "github_actions_secret" "android_keystore" {
  count = var.android_keystore_base64 != "" ? 1 : 0

  repository  = github_repository.this.name
  secret_name = "ANDROID_KEYSTORE_BASE64"
  value       = var.android_keystore_base64
}

# The repo's own CI. release.yml runs on pull_request and also has a workflow_dispatch
# trigger, which is what the merger needs to start it on a PR that has no check runs.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "release.yml"
}

# No SonarCloud here, unlike the other repos here: there is no test suite
# to measure and no project to analyse against. The gate is the build plus lint, which
# app/build.gradle sets to abortOnError so it fails the check rather than filing a
# report. The repair agent finds no project key and skips Sonar.

# --- The workflows --------------------------------------------------------------------

resource "github_repository_file" "release_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.release_workflow
  content             = file("${path.module}/workflows/release.yml")
  commit_message      = "chore: sync release workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true

  depends_on = [github_actions_secret.android_keystore]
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
