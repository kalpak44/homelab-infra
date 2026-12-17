variable "github_owner" {
  description = "GitHub user or org that owns the repository"
  type        = string
  default     = "kalpak44"
}

variable "github_token" {
  description = "GitHub PAT with repo + workflow scope (Administration, Contents, Secrets, Workflows: write)"
  type        = string
  sensitive   = true
}

variable "sonar_project_key" {
  description = "SonarCloud project key the agent queries for issues and the quality gate"
  type        = string
  default     = "bunker-party"
}

variable "sonar_organization" {
  description = "SonarCloud organization owning the project"
  type        = string
  default     = "kalpak44"
}

variable "sonar_token" {
  description = "SonarCloud token, mirrored into the Dependabot secret store so the quality gate runs on Dependabot PRs"
  type        = string
  sensitive   = true
  default     = ""
}
