# The current Auth0 plan rejects reads of prompt-screen partials. Keep the deployed signup
# customization in place without letting an inaccessible object block every tenant change.
removed {
  from = auth0_prompt_screen_partial.signup

  lifecycle {
    destroy = false
  }
}

resource "auth0_action" "signup_names" {
  name    = "Names from the sign-up form"
  runtime = "node22"
  deploy  = true

  supported_triggers {
    id      = "pre-user-registration"
    version = "v2"
  }

  code = <<-EOT
    const field = (body, name) => String(body?.[name] ?? "").trim().slice(0, 100);

    exports.onExecutePreUserRegistration = async (event, api) => {
      api.user.setUserMetadata("given_name", field(event.request.body, "ulp-given-name"));
      api.user.setUserMetadata("family_name", field(event.request.body, "ulp-family-name"));
    };
  EOT
}

resource "auth0_trigger_actions" "pre_user_registration" {
  trigger = "pre-user-registration"

  actions {
    id           = auth0_action.signup_names.id
    display_name = auth0_action.signup_names.name
  }
}

# The API reads profiles, saves name changes, and looks up recipe authors' names as the same
# application users sign in with, so it holds no second credential.
resource "auth0_client_grant" "kewbi_users" {
  client_id = auth0_client.kewbi.id
  audience  = "https://workspaced.eu.auth0.com/api/v2/"
  scopes    = ["read:users", "update:users"]
}
