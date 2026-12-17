locals {
  repository       = "kewbi"
  default_branch   = "main"
  publish_workflow = ".github/workflows/publish.yml"
  dependabot_file  = ".github/dependabot.yml"
}

# No import block: this repo is created here, unlike the adopted ones under
# terraform/github/. Once it exists the create is a no-op and apply stays idempotent.
resource "github_repository" "this" {
  name       = local.repository
  visibility = "private"

  description = "A platform for running AI agents in isolated, configurable workspaces with real-time streaming and extensible tooling."
  topics      = ["ai-agents", "llm", "workspaces", "streaming", "sandbox"]

  has_issues   = true
  has_wiki     = false
  has_projects = false

  # Squash-only keeps the auto-merged bot PRs to one commit each on main.
  allow_merge_commit     = false
  allow_squash_merge     = true
  allow_rebase_merge     = false
  allow_auto_merge       = true
  delete_branch_on_merge = true

  # `just destroy github kewbi` archives the repo — it never deletes it.
  archive_on_destroy = true
}

# Holds only the supervisor binaries VMs download for self-update. Public because a VM
# fetches them with no credential, and this repository is private.
resource "github_repository" "releases" {
  name        = "${local.repository}-releases"
  visibility  = "public"
  description = "Supervisor release binaries for kewbi workspace VMs."

  # A release needs a commit to tag.
  auto_init    = true
  has_issues   = false
  has_wiki     = false
  has_projects = false

  archive_on_destroy = true
}

# GitHub sends an invitation; access starts once it is accepted.
resource "github_repository_collaborator" "mikyjo" {
  repository = github_repository.this.name
  username   = "mikyjo"
  permission = "push"
}

# Tells the merger which workflow to dispatch when a PR has no check runs at all.
# publish.yml is the repo's single pipeline — `pull_request`, push to main, and
# `workflow_dispatch`: fmt:check, mvn verify (with the coverage floor), then SonarCloud
# with the quality gate waited on. It only publishes an image when the ref is main, so the
# merger can safely dispatch it on a dependency PR branch.
resource "github_actions_variable" "pr_check_workflow" {
  repository    = github_repository.this.name
  variable_name = "PR_CHECK_WORKFLOW"
  value         = "publish.yml"
}

# --- SonarCloud ---------------------------------------------------------------------
# publish.yml's analysis step waits on the quality gate, and the central repair agent
# reads that gate and the open issues from the SonarCloud API.
#
# `count` guards the value rather than the resource: an apply from a shell with no
# SONAR_TOKEN would otherwise overwrite the stored secret with an empty string, and
# publish.yml's `if: env.SONAR_TOKEN != ''` guard would then skip the analysis while the
# check still went green — a gate that is not gating looks exactly like one that passed.
# terraform/Justfile refuses the apply instead; these keep the stored value safe if it
# is ever run another way.
resource "github_actions_secret" "sonar" {
  count = var.sonar_token != "" ? 1 : 0

  repository  = github_repository.this.name
  secret_name = "SONAR_TOKEN"
  value       = var.sonar_token
}

# GitHub withholds Actions secrets from Dependabot-triggered runs, so without this copy
# the gate is skipped on exactly the pull requests the merger exists to merge.
resource "github_dependabot_secret" "sonar" {
  count = var.sonar_token != "" ? 1 : 0

  repository  = github_repository.this.name
  secret_name = "SONAR_TOKEN"
  value       = var.sonar_token
}

resource "github_actions_variable" "sonar_project_key" {
  repository    = github_repository.this.name
  variable_name = "SONAR_PROJECT_KEY"
  value         = var.sonar_project_key
}

# The web app is its own project. The repair agent reads every key among the
# SONAR_PROJECT_KEY* variables, so naming it _SITE puts its gate in the sweep too.
resource "github_actions_variable" "sonar_project_key_site" {
  repository    = github_repository.this.name
  variable_name = "SONAR_PROJECT_KEY_SITE"
  value         = var.sonar_project_key_web
}

# The VM manager is a third project. _API is the one slot this repo left free, so the
# repair agent sweeps its gate too.
resource "github_actions_variable" "sonar_project_key_api" {
  repository    = github_repository.this.name
  variable_name = "SONAR_PROJECT_KEY_API"
  value         = var.sonar_project_key_vm_manager
}

# Every slot above is taken, so the agent hub's gate is swept from this list.
resource "github_actions_variable" "sonar_project_keys_extra" {
  repository    = github_repository.this.name
  variable_name = "SONAR_PROJECT_KEYS_EXTRA"
  value         = var.sonar_project_keys_extra
}

resource "github_actions_variable" "sonar_organization" {
  repository    = github_repository.this.name
  variable_name = "SONAR_ORGANIZATION"
  value         = var.sonar_organization
}

# --- Cluster deploy trigger ---------------------------------------------------------
# publish.yml dispatches homelab-infra's gitops-bump-images with this, and the job's own
# GITHUB_TOKEN cannot reach another repository. Same credential homelab-infra already
# uses; Terraform only copies it here.
resource "github_actions_secret" "gh_admin_token" {
  repository  = github_repository.this.name
  secret_name = "GH_ADMIN_TOKEN"
  value       = var.github_token
}

# --- The workflows ------------------------------------------------------------------
# Every workflow this repo has is generated from `workflows/` in this dir, so it is the
# only place either one is edited. A copy hand-edited in the target repo is overwritten
# on the next apply.
#
# A content change here pushes a commit with the PAT, and a PAT push does start
# workflows — so editing publish.yml runs a full build, publish and scan. That is
# intended, and it is also why these files are only rewritten when they really change.

resource "github_repository_file" "publish_workflow" {
  repository          = github_repository.this.name
  branch              = local.default_branch
  file                = local.publish_workflow
  content             = file("${path.module}/workflows/publish.yml")
  commit_message      = "chore: sync build workflow from homelab-infra"
  commit_author       = "homelab-infra"
  commit_email        = "homelab-infra@users.noreply.github.com"
  overwrite_on_create = true

  # Pushing this file starts a run of it, and its analysis step reads SONAR_TOKEN.
  # Without this, Terraform is free to push the workflow before the secret exists and the
  # first run silently skips the gate.
  depends_on = [github_actions_secret.sonar]
}

# Dependabot is the merger's input side — no dependency PRs, nothing for the central
# dependency merger to sweep. It lives beside `workflows/` here because it lands
# beside them in the target repo: `workflows/` maps to .github/workflows/, this maps to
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
