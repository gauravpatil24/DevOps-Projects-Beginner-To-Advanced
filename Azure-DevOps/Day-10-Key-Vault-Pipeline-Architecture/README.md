# Day 10: Azure DevOps and Azure Key Vault - Integration Architecture

## Goal

Plan a secure way for an Azure DevOps YAML pipeline to retrieve secrets from the Azure Key Vault created in Day 09.

Day 09 created a Key Vault with:
- Azure RBAC authorization enabled.
- Public network access disabled.
- A Private Endpoint for the `vault` subresource.
- Private DNS zone `privatelink.vaultcore.azure.net`.
- A Key Vault Secrets User role assignment for a supplied identity.

This contribution explains the identity, permissions and network path needed by the pipeline. It is an architecture and readiness guide; it does not create an Azure DevOps service connection, change Azure permissions, run a pipeline or deploy Azure resources.

## 1. Target architecture

The design uses an Azure Resource Manager service connection configured with Workload Identity Federation (WIF), and a self-hosted Azure Pipelines agent that can reach the Key Vault Private Endpoint.

```mermaid
flowchart TB
    DEV["Developer"] -->|Push YAML / application code| ADO["Azure DevOps Pipeline"]
    ADO -->|OIDC federation via service connection| ENTRA["Microsoft Entra ID"]
    ENTRA -->|Short-lived access token| AGENT["Self-hosted Azure Pipelines Agent"]
    subgraph VNET["Existing Azure VNet or connected private network"]
      AGENT -->|DNS query| DNS["Private DNS zone\nprivatelink.vaultcore.azure.net"]
      DNS -->|Private IP answer| PE["Key Vault Private Endpoint\nvault subresource"]
      AGENT -->|HTTPS 443 over private route| PE
    end
    PE -->|Azure Private Link| KV["Azure Key Vault\nPublic network access disabled"]
    ENTRA -. "Key Vault Secrets User\nRBAC data-plane permission" .-> KV
    KV -->|Selected secret values| AGENT
    AGENT -->|Masked pipeline variables\nfor later tasks| ADO
```

**Two separate checks must succeed:**

1. **Authentication and authorization:** the service connection establishes the pipeline identity through Entra ID. Key Vault RBAC determines whether that identity can read secret values.
2. **Network connectivity:** the agent must resolve the vault hostname to the Private Endpoint IP and have a route to that private IP.

A successful login does not create network connectivity. A working private route does not grant permission to read secrets.

## 2. What each component does

| Component | Responsibility |
|---|---|
| Azure DevOps YAML pipeline | Defines when the pipeline runs and which tasks execute |
| Azure Resource Manager service connection | Gives the pipeline an Azure identity and subscription context |
| Workload Identity Federation | Establishes trust using OIDC without storing a client secret |
| Microsoft Entra ID | Issues tokens for the federated identity |
| Self-hosted agent | Runs the job from a network that can reach the private endpoint |
| Private DNS | Resolves the normal Key Vault hostname to the endpoint's private IP |
| Private Endpoint | Provides private connectivity to the Key Vault service |
| Key Vault RBAC | Authorizes the identity to read secret values |
| AzureKeyVault@2 | Later pipeline task that downloads selected secrets into pipeline variables |

The agent is the machine that executes the task. The service connection is the identity the task uses to authenticate to Azure. They are related, but they are not the same thing.

## 3. Authentication: use Workload Identity Federation

Prefer Workload Identity Federation over a long-lived client secret for the Azure Resource Manager service connection.

At a high level:

1. Create an Azure Resource Manager service connection in Azure DevOps.
2. Configure it to use Workload Identity Federation.
3. Azure DevOps provides federation details for the connection.
4. A federated identity credential in Microsoft Entra ID trusts the matching Azure DevOps issuer and subject.
5. During a pipeline run, Azure DevOps requests a short-lived token and exchanges it for an Azure access token.

The pipeline does not need a client secret stored in YAML or a secret variable.

**Important:** WIF solves the credential problem. It does not give the agent access to a private IP address, and it does not automatically grant Key Vault data-plane permissions.

## 4. Authorization: grant only the required Key Vault role

For a pipeline that only needs to retrieve secret values, assign:

**Key Vault Secrets User**

Assign it to the service connection's Microsoft Entra application/service principal identity at the scope of the specific Key Vault.

This is a data-plane role. It allows reading secret contents; it does not grant broad permission to manage the vault or create/delete secrets.

Keep these identities and permissions distinct:

| Identity | Typical responsibility |
|---|---|
| Terraform deployment identity | Creates or updates the Key Vault, Private Endpoint, DNS and role assignments |
| Azure DevOps pipeline service connection identity | Reads the required secret values during a pipeline run |
| Self-hosted agent operating-system identity | Runs the agent process; should use a low-privilege local account |

Do not automatically give the pipeline identity Contributor, Owner or subscription-wide permissions just to read secrets. The pipeline identity generally needs the Key Vault data-plane role, while the identity that manages Azure resources has separate management-plane permissions.

Role assignment changes can take time to propagate. If access is denied immediately after assigning the role, verify the principal object ID and scope, then allow time for propagation before troubleshooting further.

## 5. Network: why use a self-hosted agent?

The Day 09 vault has public network access disabled. A pipeline agent must therefore reach the vault through an approved private network path.

A self-hosted agent can run:
- On an Azure VM in the VNet.
- On a VM in a peered VNet with the required routing and DNS.
- On-premises or in another network connected through VPN or ExpressRoute, with private DNS forwarding configured.

For this project, the simplest learning setup is a self-hosted agent VM in the VNet that is linked to the Key Vault private DNS zone.

### Network readiness checklist

- [ ] The agent VM is running and registered in an Azure DevOps agent pool.
- [ ] The agent has a route to the Key Vault Private Endpoint private IP.
- [ ] Outbound HTTPS (TCP 443) from the agent to the vault private IP is allowed.
- [ ] The agent resolves `<vault-name>.vault.azure.net` through the private DNS chain.
- [ ] The private DNS zone `privatelink.vaultcore.azure.net` is linked to the agent's VNet, or reachable through the configured DNS forwarding path.
- [ ] Any NSG, user-defined route, firewall or network virtual appliance permits the required traffic.
- [ ] The Private Endpoint connection is approved and provisioned.

From the agent machine, DNS can be checked with:

```bash
nslookup <vault-name>.vault.azure.net
```

The result should ultimately resolve to the Private Endpoint's private IP. A DNS lookup alone does not prove that TCP connectivity or Key Vault authorization works.

A basic TCP connectivity check from a Linux agent is:

```bash
nc -vz <vault-name>.vault.azure.net 443
```

Use the equivalent connectivity tool available on your agent operating system if `nc` is not installed.

## 6. Choose the right Key Vault integration pattern

Azure DevOps supports more than one way to consume Key Vault secrets. The network path differs, so do not treat these options as interchangeable.

| Pattern | Where the Key Vault request originates | Considerations |
|---|---|---|
| Azure DevOps variable group linked to Key Vault | Azure DevOps service when configuring/refreshing the link; agent at job runtime for linked values | The Azure DevOps service-side access path must also be allowed by the vault network configuration. A private endpoint alone does not make the Azure DevOps service able to reach the private IP. |
| `AzureKeyVault@2` task | The pipeline agent running the task | A self-hosted agent with private network and DNS connectivity can query the vault through its Private Endpoint. This is the pattern used in the next stages of this learning project. |

For this private-only Key Vault exercise, use **AzureKeyVault@2 on a self-hosted agent**. It keeps the secret retrieval request on the private network path from the agent to the vault.

The linked variable-group option is not universally unsupported. It has a different service-side networking requirement; do not assume that creating a Private Endpoint by itself is enough for the Azure DevOps service to reach the vault.

## 7. What the later YAML task will do

The next implementation day will add a task similar to this:

```yaml
pool:
  name: 'private-agent-pool'

steps:
- task: AzureKeyVault@2
  displayName: 'Retrieve secrets from Key Vault'
  inputs:
    azureSubscription: 'sc-keyvault-wif'
    KeyVaultName: 'YOUR_KEY_VAULT_NAME'
    SecretsFilter: 'app-password,api-token'
    RunAsPreJob: false
```

Replace the pool, service connection and vault placeholders with the values created in your environment.

The task downloads only the secrets named in `SecretsFilter` and exposes them as pipeline variables for subsequent tasks. The example is a design preview, not a runnable pipeline yet. The service connection, RBAC assignment, agent pool and private network path must be configured first.

**Secret-handling rules:**
- Retrieve only the secrets required by the job; avoid `SecretsFilter: '*'` unless there is a clear reason.
- Never use `echo`, `Write-Host` or debug output to print secret values.
- Map secrets into task environment variables when scripts need them.
- Do not write secret values to artifacts, source files, build logs or command-line arguments.
- Restrict which pipelines can use the service connection.
- Treat self-hosted agents as sensitive infrastructure: isolate pools, patch agents and run them with low-privilege operating-system accounts.

## 8. Prerequisites before Day 11

Use this checklist before configuring the service connection and permissions:

### Azure
- [ ] Day 09 Key Vault deployment exists.
- [ ] Key Vault uses RBAC authorization.
- [ ] Public network access is disabled as intended.
- [ ] Private Endpoint connection is approved.
- [ ] Private DNS zone and VNet link exist.
- [ ] The pipeline service connection identity's Entra application/client ID and service principal object ID can be identified.
- [ ] The person configuring access has permission to create the required role assignment.

### Azure DevOps
- [ ] An Azure DevOps organization and project are available.
- [ ] A project administrator can create service connections.
- [ ] A self-hosted agent pool is available, or an agent VM can be prepared.
- [ ] The pipeline can be authorized to use the intended service connection.
- [ ] The service connection will use Workload Identity Federation.

### Network
- [ ] The self-hosted agent is in the VNet or a connected private network.
- [ ] Private DNS resolution works from the agent.
- [ ] HTTPS connectivity to the vault's private endpoint works from the agent.

Do not paste real secret values, client secrets, access tokens or private keys into this repository.

## 9. Troubleshooting map

| Symptom | First checks |
|---|---|
| Service connection authentication fails | WIF issuer, subject, audience, tenant, application/client ID and service connection configuration |
| Authentication succeeds but Key Vault returns 403 | Key Vault Secrets User role, principal object ID, vault scope and RBAC propagation |
| Vault hostname resolves to a public IP | Private DNS zone, VNet link and custom DNS forwarding |
| Vault hostname does not resolve | DNS configuration on the agent and private DNS forwarding path |
| DNS resolves privately but connection times out | Routing, NSG, firewall, TCP 443 and Private Endpoint state |
| Works from a VM but not from the pipeline | Confirm the pipeline is using the expected self-hosted pool and agent |
| Pipeline cannot find the service connection | Service connection name and pipeline authorization |
| Secret variable is empty or unavailable | Secret name/filter, task execution result and subsequent task scope |

Troubleshoot in this order: **identity → RBAC → DNS → network route → task configuration**. This avoids changing permissions when the real problem is DNS or connectivity.

## 10. Day 11 preview

Day 11 will configure the Azure Resource Manager service connection with Workload Identity Federation and grant the pipeline identity the minimum Key Vault Secrets User permission.

Day 12 will add the AzureKeyVault@2 task to a YAML pipeline. Day 13 will use the retrieved values safely in a later task. Day 14 will cover troubleshooting and security hardening.

## Official references

- [Access a private Key Vault from your pipeline](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/key-vault-access)
- [Use Azure Key Vault secrets in Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/azure-key-vault)
- [AzureKeyVault@2 task reference](https://learn.microsoft.com/en-us/azure/devops/pipelines/tasks/deploy/azure-key-vault)
- [Secure agents, projects and containers](https://learn.microsoft.com/en-us/azure/devops/pipelines/security/infrastructure)
- [Azure Key Vault RBAC guide](https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide)
- [Azure Key Vault Private Link](https://learn.microsoft.com/en-us/azure/key-vault/general/private-link-service)

---

**Day 10: Azure DevOps and Azure Key Vault integration architecture**
