locals {
  repository       = "forma-dsl"
  default_branch   = "main"
  release_workflow = ".github/workflows/release.yml"
  pages_workflow   = ".github/workflows/pages.yml"
  dependabot_file  = ".github/dependabot.yml"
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

  description = "A declarative DSL for parametric CAD and 3D modeling, with an MCP server, browser editor, and live WebGL previews. JavaScript monorepo published to npm."
  topics = [
    "dsl",
    "declarative",
    "cad",
    "3d-modeling",
    "computer-graphics",
    "constructive-solid-geometry",
    "parametric-modeling",
    "parser",
    "language-design",
    "javascript",
    "typescript",
    "webassembly",
    "mcp",
    "threejs",
    "monorepo",
  ]

  has_issues   = true
  has_wiki     = false
  has_projects = false

  # Squash-only keeps the auto-merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # `just destroy github forma-dsl` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# The repo's own CI. release.yml runs on pull_request and also has a workflow_dispatch
# trigger, which is what the merger needs to start it on a PR that has no check runs.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "release.yml"
}

# --- SonarCloud ---------------------------------------------------------------------
# release.yml's analysis step waits on the quality gate, so a failing gate fails the check
# the merger refuses to merge without. The repair agent reads the gate from the API to
# learn which rule failed, because sonar-scanner exits 3 without naming one.
#
# `count` guards the value rather than the resource: an apply with SONAR_TOKEN unset in the
# environment would otherwise overwrite the stored secret with an empty string and disable
# the gate.
resource "github_actions_secret" "sonar" {
  count = var.sonar_token != "" ? 1 : 0

  repository  = github_repository.this.name
  secret_name = "SONAR_TOKEN"
  value       = var.sonar_token
}

# The same key in the second store: GitHub withholds Actions secrets from
# Dependabot-triggered runs, so without it the guard above skips the analysis on exactly
# the PRs the merger merges, and the check goes green with no gate.
resource "github_dependabot_secret" "sonar" {
  count = var.sonar_token != "" ? 1 : 0

  repository      = github_repository.this.name
  secret_name     = "SONAR_TOKEN"
  plaintext_value = var.sonar_token
}

resource "github_actions_variable" "sonar_project_key" {
  repository    = github_repository.this.name
  variable_name = "SONAR_PROJECT_KEY"
  value         = var.sonar_project_key
}

resource "github_actions_variable" "sonar_organization" {
  repository    = github_repository.this.name
  variable_name = "SONAR_ORGANIZATION"
  value         = var.sonar_organization
}

# --- npm ----------------------------------------------------------------------------
# No secret. npm authenticates release.yml by its OIDC identity — the repository and the
# workflow filename are registered as a trusted publisher on the package itself, so there
# is no credential here to rotate or leak. Do not reintroduce NPM_TOKEN: a granular token
# cannot satisfy the account's publish 2FA, so one was measured to fail from CI outright.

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
}

resource "github_repository_file" "pages_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.pages_workflow
  content             = file("${path.module}/workflows/pages.yml")
  commit_message      = "chore: sync pages workflow from homelab-infra"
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
