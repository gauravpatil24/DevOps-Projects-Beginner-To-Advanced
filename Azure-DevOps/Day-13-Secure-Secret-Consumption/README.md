# Day 13: Use Key Vault secrets safely in a deployment smoke test

## Goal

Continue from Day 12. Retrieve one password from Azure Key Vault, pass it to a PowerShell task through an environment variable, and use it for an authenticated HTTPS health check.

This is a reusable example for an API that supports HTTP Basic authentication. It does not deploy an application, create Azure resources, or contact a real endpoint until you configure and run it in your own environment.

## Flow

~~~mermaid
flowchart TD
    A["Azure DevOps pipeline"] --> B["AzureKeyVault@2"]
    B --> C["Private Azure Key Vault"]
    C --> D["appPassword secret"]
    D --> E["Secret pipeline variable"]
    E --> F["PowerShell task environment"]
    F --> G["HTTPS health endpoint"]
    G --> H["HTTP success or safe failure"]
~~~

The password is never placed in the script, YAML content, command-line arguments, logs, or build artifacts.

## Files

~~~text
Day-13-Secure-Secret-Consumption/
|-- azure-pipelines-secure-deployment.yml
|-- scripts/
|   |-- smoke-test.ps1
|-- README.md
~~~

| File | Purpose |
|---|---|
| azure-pipelines-secure-deployment.yml | Retrieves the secret and runs the smoke test |
| scripts/smoke-test.ps1 | Calls the configured HTTPS health endpoint using Basic authentication |
| README.md | Setup, execution and troubleshooting guide |

## Prerequisites

- Complete the Day 11 WIF service connection setup and Day 12 Key Vault pipeline setup.
- Use the service connection name configured in the YAML, or change sc-keyvault-wif.
- Use a self-hosted agent with private DNS and network access to the Key Vault Private Endpoint.
- Grant the pipeline identity the **Key Vault Secrets User** role at the vault scope.
- Store the API password in Key Vault as appPassword. Never commit the value.
- Have an API endpoint that supports HTTP Basic authentication over HTTPS and exposes a health path such as /health.
- Use an agent with PowerShell 7.

## Configure the pipeline

Update these placeholders in azure-pipelines-secure-deployment.yml:

| Setting | Example | Notes |
|---|---|---|
| YOUR_PRIVATE_AGENT_POOL | private-linux-agents | Agent pool with private network access |
| sc-keyvault-wif | Your service connection | Must be authorized for this pipeline |
| YOUR_KEY_VAULT_NAME | Your vault name | Do not put secrets here |
| API_BASE_URL | https://api.example.com | Must use HTTPS |
| API_USERNAME | health-check-user | Non-secret account name |
| API_HEALTH_PATH | /health | Health endpoint path |

The password is retrieved from Key Vault and mapped to APP_PASSWORD only for the PowerShell task. Keep the API username and endpoint in ordinary pipeline variables; store credentials and tokens in Key Vault.

## How the script works

1. Checks that all required environment variables are present.
2. Rejects a non-HTTPS base URL.
3. Builds a credential object in memory.
4. Sends an authenticated GET request to the health endpoint.
5. Reports the HTTP success status without printing response content or credentials.
6. Returns a safe failure message if the request fails.

The script does not echo the password, serialize the credential, save it to disk, or publish it as an artifact. The API must support Basic authentication; do not use this sample unchanged for bearer-token or OAuth APIs.

## Run it

1. Commit the three Day 13 files.
2. In Azure DevOps, create a YAML pipeline using Azure-DevOps/Day-13-Secure-Secret-Consumption/azure-pipelines-secure-deployment.yml.
3. Replace the placeholders and confirm the Key Vault secret exists.
4. Confirm the self-hosted agent can resolve and reach the private Key Vault.
5. Run the pipeline and inspect only the task result and HTTP status message.

A successful run is not claimed by this sample. It depends on your service connection, Key Vault permissions, private networking, and API endpoint configuration.

## Troubleshooting

| Symptom | Check |
|---|---|
| Key Vault task returns 403 | Key Vault Secrets User role, correct identity object ID and vault scope |
| Secret variable is empty | Secret name, enabled state, Key Vault task result and environment mapping |
| HTTPS validation fails | API base URL must start with https:// |
| DNS or connection timeout | Agent DNS, private endpoint route, firewall and TCP 443 |
| HTTP 401 or 403 | API username, secret value, authentication scheme and API permissions |
| HTTP 404 | Health path and API routing |
| HTTP 5xx | API health and downstream dependencies |

## Security checks

- Retrieve only the secret required by this job.
- Keep RunAsPreJob: false so the secret is not exposed to every task in the job.
- Map the secret to the task environment rather than embedding it in a script or command argument.
- Never print the secret, authorization header, credential object or response body.
- Do not enable shell tracing or verbose request logging around credentials.
- Restrict service connection authorization and self-hosted agent pool access.
- Protect pipeline YAML changes through repository branch policies.
- Use a dedicated, least-privilege API account for health checks.

## What comes next?

A future exercise can cover a different authentication pattern, such as OAuth client credentials or a managed identity, rather than repeating this Basic-auth example.

## References

- [AzureKeyVault@2 task reference](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/azure-key-vault-v2)
- [Azure Pipelines secret variables](https://learn.microsoft.com/en-us/azure/devops/pipelines/process/variables#secret-variables)
- [PowerShell Invoke-WebRequest](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/invoke-webrequest)
