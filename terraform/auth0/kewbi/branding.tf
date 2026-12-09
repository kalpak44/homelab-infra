# Auth0's sign-in and sign-up pages follow the Kewbi brand guide: calm zinc, an ink primary
# button, tangerine 700 for links and focus, Inter for text and Outfit for the title. The app's
# colours live in apps/web, so change both together.
resource "auth0_branding_theme" "this" {
  display_name = "kewbi"

  borders {
    button_border_radius = 8
    button_border_weight = 1
    buttons_style        = "rounded"
    input_border_radius  = 8
    input_border_weight  = 1
    inputs_style         = "rounded"
    show_widget_shadow   = true
    widget_border_weight = 1
    widget_corner_radius = 12
  }

  colors {
    # Auth0 defaults these to its own purple, which shows on every focused input.
    base_focus_color          = "#b84a12"
    base_hover_color          = "#18181b"
    body_text                 = "#71717a"
    error                     = "#be123c"
    header                    = "#18181b"
    icons                     = "#71717a"
    input_background          = "#ffffff"
    input_border              = "#d4d4d8"
    input_filled_text         = "#18181b"
    input_labels_placeholders = "#71717a"
    links_focused_components  = "#b84a12"
    primary_button            = "#18181b"
    primary_button_label      = "#ffffff"
    secondary_button_border   = "#d4d4d8"
    secondary_button_label    = "#3f3f46"
    success                   = "#059669"
    widget_background         = "#ffffff"
    widget_border             = "#e4e4e7"
  }

  fonts {
    # The site serves the font with a CORS header for auth.kewbi.ai; without it the browser
    # refuses the cross-origin file and the page falls back to the system sans.
    font_url            = "https://kewbi.ai/fonts/inter-400.ttf"
    links_style         = "normal"
    reference_text_size = 14

    body_text {
      bold = false
      size = 100
    }

    buttons_text {
      bold = false
      size = 100
    }

    input_labels {
      bold = false
      size = 100
    }

    links {
      bold = true
      size = 100
    }

    title {
      bold = true
      size = 150
    }

    subtitle {
      bold = false
      size = 100
    }
  }

  page_background {
    background_color = "#fafafa"
    page_layout      = "center"
  }

  # The site publishes this logo for the mail too.
  widget {
    header_text_alignment = "left"
    logo_height           = 32
    logo_position         = "left"
    logo_url              = "https://kewbi.ai/mail-logo.png"
    social_buttons_layout = "bottom"
  }
}

# The same words as the app's sign-in card, so the hand-over reads as one page.
resource "auth0_prompt_custom_text" "login" {
  prompt   = "login"
  language = "en"
  body = jsonencode({
    login = {
      title       = "Sign in"
      description = "Welcome back. Pick up where your agents left off."
    }
  })
}

resource "auth0_prompt_custom_text" "signup" {
  prompt   = "signup"
  language = "en"
  body = jsonencode({
    signup = {
      title       = "Create account"
      description = "You will get an email to verify your address before your first sign-in."
    }
  })
}

# Auth0 lets a prompt carry extra fields only once a page template exists. Besides Auth0's own
# head and widget, it only sets the brand's display face, Outfit, on the title.
resource "auth0_branding" "this" {
  logo_url = "https://kewbi.ai/mail-logo.png"

  universal_login {
    body = <<-EOT
      <!DOCTYPE html>
      <html lang="{{locale}}">
        <head>
          {%- auth0:head -%}
          <style>
            @font-face { font-family: "Outfit"; font-weight: 600; font-display: swap; src: url("https://kewbi.ai/fonts/outfit-600.ttf") format("truetype"); }
            h1 { font-family: "Outfit", "Inter", ui-sans-serif, system-ui, sans-serif; font-weight: 600; letter-spacing: -0.01em; }
          </style>
        </head>
        <body class="_widget-auto-layout">
          {%- auth0:widget -%}
        </body>
      </html>
    EOT
  }
}
