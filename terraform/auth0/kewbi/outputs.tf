output "client_id" {
  value = auth0_client.kewbi.client_id
}

# Goes into secret/kewbi-secrets as auth0-client-secret.
output "client_secret" {
  value     = auth0_client_credentials.kewbi.client_secret
  sensitive = true
}

output "dev_client_id" {
  value = auth0_client.kewbi_dev.client_id
}

# Goes into secret/kewbi-dev-secrets as auth0-client-secret, which local development reads.
output "dev_client_secret" {
  value     = auth0_client_credentials.kewbi_dev.client_secret
  sensitive = true
}
