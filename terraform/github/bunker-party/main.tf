locals {
  repository       = "bunker-party"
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
  name       = local.repository
  visibility = "public"

  # Kept as-is on the live repo — listed explicitly so Terraform doesn't blank them.
  description = "A light, fast browser-based party game inspired by Bunker."

  has_issues   = true
  has_wiki     = true
  has_projects = true

  # Squash-only keeps the auto-merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # `just destroy github bunker-party` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# Tells the merger which workflow to dispatch when a PR has no check runs at all.
# publish.yml is the repo's single pipeline — `pull_request`, push to main, and
# `workflow_dispatch`: fmt:check, mvn verify, then SonarCloud with the quality gate
# waited on. It only publishes an image when the ref is main, so the merger can safely
# dispatch it on a dependency PR branch.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "publish.yml"
}

# --- SonarCloud ---------------------------------------------------------------------
# The repair agent reads the quality gate and open issues from the SonarCloud
# API, and publish.yml's analysis step waits on the gate. The Actions copy of SONAR_TOKEN
# predates this layer and is still owned by the repo; only the non-secret coordinates
# and the Dependabot mirror below live here.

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

# --- Cluster deploy trigger ---------------------------------------------------------
# publish.yml's deploy job dispatches homelab-infra's gitops-bump-images once the image is
# in GHCR, and the job's own GITHUB_TOKEN is scoped to this repo and cannot dispatch
# another one. Same credential homelab-infra already uses; Terraform only copies it here.
resource "github_actions_secret" "homelab_dispatch" {
  repository  = github_repository.this.name
  secret_name = "GH_ADMIN_TOKEN"
  value       = var.github_token
}

# --- The workflows ------------------------------------------------------------------
# Every workflow this repo has is generated from `workflows/` in this dir, so it is the
# only place either one is edited. A copy hand-edited in the target repo is overwritten
# on the next apply.
#
# publish.yml is this repo's CI *and* its deploy trigger, which is why it lives here rather
# than in the repo: the `deploy` job it ends with dispatches homelab-infra's own
# gitops-bump-images workflow, and the app name it passes (`bunker-game-app`) has to
# agree with gitops/Justfile's `apps` list. Splitting the two halves across repos means a
# rename in one silently breaks the other.
#
# A content change here pushes a commit with the PAT, and a PAT push does start workflows
# — so editing publish.yml runs a full build, publish and deploy. That is intended, and it
# is also why the file is only rewritten when it really changes.

resource "github_repository_file" "publish_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.publish_workflow
  content             = file("${path.module}/workflows/publish.yml")
  commit_message      = "chore: sync build workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true

  # Pushing this file starts a run of it, and its deploy job reads GH_ADMIN_TOKEN. Without
  # this, Terraform is free to push the workflow before the secret exists and the very
  # first run fails on an empty token — a red run that looks like a workflow bug.
  depends_on = [github_actions_secret.homelab_dispatch]
}

# Dependabot is the merger's input side — no dependency PRs, nothing for the central
# dependency merger to sweep, which is the state this repo was actually in while
# Renovate's token sat expired. It lives beside `workflows/` here because it lands beside
# them in the target repo: `workflows/` maps to .github/workflows/, this maps to
# .github/dependabot.yml.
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
