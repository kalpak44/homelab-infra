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

variable "deepseek_api_key" {
  description = "DeepSeek API key, published to the repo as the DEEPSEEK_APIKEY secret"
  type        = string
  sensitive   = true
}

variable "deepseek_model" {
  description = "DeepSeek model the PR agent runs against"
  type        = string
  default     = "deepseek-v4-flash"
}

variable "sonar_project_key" {
  description = "SonarCloud project key the agent queries for issues and the quality gate"
  type        = string
  default     = "workspaced-ai-api"
}

variable "sonar_project_key_web" {
  description = "SonarCloud project key of the web app, published as SONAR_PROJECT_KEY_SITE"
  type        = string
  default     = "workspaced-ai-web"
}

variable "sonar_project_key_vm_manager" {
  description = "SonarCloud project key of the VM manager, published as SONAR_PROJECT_KEY_API"
  type        = string
  default     = "workspaced-ai-vm-manager"
}

variable "sonar_project_keys_extra" {
  description = "Further SonarCloud project keys, space-separated, published as SONAR_PROJECT_KEYS_EXTRA"
  type        = string
  default     = "workspaced-ai-agent-hub workspaced-ai-new-web"
}

variable "sonar_organization" {
  description = "SonarCloud organization owning the project"
  type        = string
  default     = "kalpak44"
}

variable "sonar_token" {
  description = "SonarCloud token, stored in both secret stores so the quality gate also runs on Dependabot PRs"
  type        = string
  sensitive   = true
  default     = ""
}
