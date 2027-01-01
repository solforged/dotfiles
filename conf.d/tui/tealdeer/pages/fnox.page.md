# fnox

> Secrets manager with age and Bitwarden/Vaultwarden (`rbw`) providers.
> More information: <https://fnox.jdx.dev>.

- Encrypt and store a secret using the configured provider:

`fnox set {{SECRET_NAME}}`

- Run a command with secrets injected into its environment:

`fnox exec -- {{command}}`

- Verify that all active secrets resolve without printing values:

`fnox check`

- Diagnose configuration, providers, and environment:

`fnox doctor`

- Inspect local secret access audit logs (names and commands only):

`fnox audit`

- Re-encrypt secrets after adding or rotating a recipient key:

`fnox reencrypt`

- Run a command behind `fnox` HTTPS header-injection proxy with sandboxed placeholders:

`fnox proxy run --sandbox -- {{command}}`
