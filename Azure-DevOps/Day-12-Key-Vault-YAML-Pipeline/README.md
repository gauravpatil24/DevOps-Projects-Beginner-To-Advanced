# Day 12: Retrieve Azure Key Vault Secrets in an Azure DevOps YAML Pipeline

## Goal

Use the Workload Identity Federation (WIF) service connection from Day 11 to retrieve one selected secret from the private Azure Key Vault built in Day 09.

This contribution turns the architecture from Day 10 and the identity setup from Day 11 into a concrete YAML pipeline. It uses the `AzureKeyVault@2` task and a self-hosted agent that can reach the Key Vault Private Endpoint.

This is a sample configuration. It does not create a service connection, assign Azure permissions, create a secret, run a pipeline or deploy Azure resources.

## 1. How the pipeline works

```mermaid
flowchart TD
    A["Commit YAML to main"] --> B["Azure DevOps Pipeline"]
    B --> C["Private self-hosted agent"]
    B --> D["WIF service connection"]
    D --> E["Microsoft Entra ID"]
    E --> C
    C --> F["AzureKeyVault@2"]
    F --> G["Key Vault private DNS and endpoint"]
    G --> H["Azure Key Vault"]
    H --> I["Selected appPassword secret"]
    I --> F
    F --> J["Pipeline secret variable"]
    J --> K["Later task environment variable"]
    K --> L["Check availability without printing value"]
```

The pipeline has three separate requirements:

1. **Authentication:** the WIF service connection must successfully authenticate the pipeline identity.
2. **Authorization:** that identity must have permission to read secrets from the target Key Vault.
3. **Network connectivity:** the agent running `AzureKeyVault@2` must resolve the vault hostname privately and reach the Private Endpoint over HTTPS.

WIF does not create a network route. A private endpoint does not grant permission to read secrets.

## 2. Files in this folder

```text
Day-12-Key-Vault-YAML-Pipeline/
|-- azure-pipelines-keyvault.yml
|-- README.md
```

| File | Purpose |
|---|---|
| `azure-pipelines-keyvault.yml` | Example pipeline that retrieves one selected secret and maps it to a task environment variable |
| `README.md` | Setup, prerequisites, execution and troubleshooting guide |

## 3. Before using the pipeline

Confirm that the following are already configured:

### Azure DevOps

- An Azure DevOps project and repository.
- The WIF-based Azure Resource Manager service connection from Day 11.
- The service connection name used in this example: `sc-keyvault-wif`. Change it in YAML if your connection has a different name.
- The pipeline is authorized to use that service connection. Keep authorization limited to the intended pipeline.
- A self-hosted agent pool. Replace `YOUR_PRIVATE_AGENT_POOL` with its exact name.

### Azure

- The Key Vault from Day 09 exists. Replace `YOUR_KEY_VAULT_NAME` with its actual name.
- The vault uses Azure RBAC authorization.
- The identity behind the WIF service connection has the **Key Vault Secrets User** role at the target vault scope. The role must be assigned to the service principal object ID (or managed identity principal ID), not the app registration client ID.
- A secret named `appPassword` exists in the vault. This is a sample secret name; do not put its value in this repository.

### Network

- The self-hosted agent runs in the VNet or a connected private network with a route to the Key Vault Private Endpoint.
- The agent resolves the normal Key Vault hostname through the private DNS configuration.
- Outbound HTTPS (TCP 443) to the endpoint is allowed.
- The Private Endpoint connection is approved and provisioned.

Microsoft's guidance for a private-only Key Vault is to use a self-hosted agent or a suitable VM Scale Set agent with private network line-of-sight and private DNS resolution. A Microsoft-hosted agent does not automatically have access to your private endpoint.

## 4. Understand the YAML

### Trigger and agent pool

```yaml
trigger:
  branches:
    include:
      - main

pool:
  name: 'YOUR_PRIVATE_AGENT_POOL'
```

The pipeline runs for changes to the `main` branch and uses the named self-hosted pool. The pool must contain an online, compatible agent with access to the private Key Vault network.

### Retrieve only the required secret

```yaml
- task: AzureKeyVault@2
  displayName: 'Retrieve selected secret from Azure Key Vault'
  inputs:
    azureSubscription: 'sc-keyvault-wif'
    KeyVaultName: 'YOUR_KEY_VAULT_NAME'
    SecretsFilter: 'appPassword'
    RunAsPreJob: false
```

| Input | Meaning |
|---|---|
| `azureSubscription` | Name of the Azure Resource Manager service connection using WIF |
| `KeyVaultName` | Target Key Vault name |
| `SecretsFilter` | Comma-separated list of secret names to retrieve; this example requests only `appPassword` |
| `RunAsPreJob` | Set to `false`, so the task runs in sequence and the secret is made available to subsequent tasks rather than every task in the job |

Avoid using `SecretsFilter: '*'` unless the job genuinely needs every secret in the vault. Retrieve the smallest set needed.

### Map the secret to a later task

```yaml
- pwsh: |
    if ([string]::IsNullOrWhiteSpace($env:APP_PASSWORD)) {
      throw "The expected secret was not available to this task."
    }

    Write-Host "Secret retrieval and environment mapping succeeded."
  displayName: 'Verify secret is available without displaying it'
  env:
    APP_PASSWORD: $(appPassword)
```

The Key Vault task exposes retrieved secrets as pipeline variables. The later task maps the variable to an environment variable named `APP_PASSWORD`.

The script checks only whether a value is present. It does not print, transform, save or publish the secret. The actual secret value is deliberately absent from this repository.

**Important:** do not add commands such as `Write-Host $env:APP_PASSWORD`, `echo $APP_PASSWORD`, or debugging statements that reveal secret values. Masking in pipeline logs is a safeguard, not permission to print secrets.

## 5. Add the YAML file as a pipeline

1. Push this repository contribution to GitHub.
2. In Azure DevOps, open **Pipelines → New pipeline**.
3. Select the repository containing this project.
4. Choose the existing YAML file option.
5. Select `Azure-DevOps/Day-12-Key-Vault-YAML-Pipeline/azure-pipelines-keyvault.yml`.
6. Review the YAML and replace the agent pool and Key Vault placeholders.
7. Confirm the service connection name matches the connection created in Day 11.
8. Save the pipeline and authorize only the intended service connection if prompted.
9. Run it only after the Azure, RBAC and private network prerequisites have been verified.

Do not add real secret values to YAML, repository files, pipeline parameters or screenshots.

## 6. Expected result

When the configuration is correct:

1. The pipeline starts on the configured self-hosted agent.
2. The service connection authenticates using WIF.
3. `AzureKeyVault@2` requests only `appPassword`.
4. Key Vault authorizes the request using the pipeline identity's data-plane role.
5. The task exposes the retrieved value as a secret pipeline variable.
6. The following PowerShell task receives it through `APP_PASSWORD` and prints only a non-sensitive success message.

A successful pipeline run is not claimed by this repository example. You must run it in an environment where the prerequisites are configured.

## 7. Troubleshooting

| Symptom | What to check |
|---|---|
| Service connection not found or not authorized | Exact service connection name and pipeline authorization |
| WIF token or authentication error | Federated credential issuer, subject, audience, tenant and identity |
| Key Vault returns 403 Forbidden | Key Vault Secrets User assignment, principal object ID, vault scope and RBAC propagation |
| Public network access / private link error | Confirm the task is running on the expected self-hosted agent and the private endpoint is approved |
| Vault hostname resolves publicly | Private DNS zone, VNet link and custom DNS forwarding |
| DNS lookup fails | Agent DNS configuration and forwarding path to the private DNS zone |
| Connection times out | Route, NSG, firewall, network appliance and TCP 443 |
| Secret cannot be found | Exact secret name, enabled state and `SecretsFilter` value |
| Later task cannot use the variable | Confirm the Key Vault task succeeded and the variable name matches the secret name |

Useful checks from the self-hosted agent:

```bash
nslookup YOUR_KEY_VAULT_NAME.vault.azure.net
```

The DNS response should follow the private DNS chain and resolve to the Private Endpoint's private IP. A DNS response alone does not prove that HTTPS connectivity or authorization works.

For Linux agents, a basic TCP check is:

```bash
nc -vz YOUR_KEY_VAULT_NAME.vault.azure.net 443
```

Use an equivalent connectivity test for your agent operating system if `nc` is not installed.

## 8. Security checklist

- Use WIF rather than a long-lived client secret.
- Authorize only the intended pipeline to use the service connection.
- Grant Key Vault Secrets User at the specific vault scope.
- Retrieve only the secret names required by the job.
- Keep `RunAsPreJob: false` unless there is a justified need to expose secrets to all tasks in the job.
- Map secret variables to task environment variables.
- Never print secret values or pass them as command-line arguments.
- Never commit real secret values, tokens, certificates or credentials.
- Protect the main branch and restrict who can edit pipeline YAML.
- Treat self-hosted agents as sensitive infrastructure and restrict access to their pool.

## 9. What comes next?

**Day 13:** Use retrieved secrets in a realistic deployment task, with safe variable handling and no secret leakage to logs, command lines or artifacts.

## Official references

- [AzureKeyVault@2 task reference](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/reference/azure-key-vault-v2)
- [Use Azure Key Vault secrets in Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/azure-key-vault)
- [Access a private Key Vault from your pipeline](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/key-vault-access)
- [Azure Key Vault RBAC guide](https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide)

---

**Day 12: Azure Key Vault integration with an Azure DevOps YAML pipeline**
