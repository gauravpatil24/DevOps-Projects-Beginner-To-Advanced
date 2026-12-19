# Day 11: Configure an Azure DevOps Workload Identity Federation Service Connection

## Goal

Create the identity and permissions that an Azure DevOps pipeline will use to retrieve secrets from the private Azure Key Vault built in Day 09.

This guide focuses on an Azure Resource Manager service connection using **Workload Identity Federation (WIF)**. WIF uses OpenID Connect (OIDC) to establish trust between Azure DevOps and Microsoft Entra ID, avoiding a long-lived client secret in the pipeline.

This is a configuration guide. It does not create a real service connection, change an Azure subscription, assign a role in your tenant or deploy resources.

## 1. How the authentication flow works

```mermaid
sequenceDiagram
    participant Pipeline as Azure DevOps Pipeline
    participant ADO as Azure DevOps Service Connection
    participant Entra as Microsoft Entra ID
    participant KV as Azure Key Vault

    Pipeline->>ADO: Request credentials for authorized service connection
    ADO->>Entra: Present OIDC assertion
    Entra->>Entra: Validate issuer, subject and audience
    Entra-->>ADO: Issue short-lived Azure access token
    ADO-->>Pipeline: Authenticated Azure context
    Pipeline->>KV: Request secret over private network
    KV->>KV: Evaluate Key Vault RBAC role
    KV-->>Pipeline: Return permitted secret value
```

The flow has two independent requirements:

- **Identity and authorization:** Entra ID must trust the federated identity, and the identity must have permission to read secrets.
- **Network access:** the agent running the task must reach the Key Vault Private Endpoint and resolve the vault hostname privately. WIF does not provide network connectivity.

For this project, Day 10 selected a self-hosted agent connected to the VNet or an approved private network.

## 2. Understand the identity values

These values are easy to confuse. Keep them separate:

| Value | What it identifies | Where it is used |
|---|---|---|
| Application (client) ID | The app registration / application identity | Azure DevOps service connection authentication |
| Service principal object ID | The enterprise application instance in a tenant | Azure RBAC role assignment principal |
| Directory (tenant) ID | The Microsoft Entra tenant | Token issuer and service connection configuration |
| Subscription ID | The Azure subscription | Azure Resource Manager scope selection |
| Issuer | The trusted token issuer URL | Federated credential trust |
| Subject | The workload identity represented by the token | Federated credential trust |
| Audience | The token audience expected by the identity provider | Federated credential trust |

**Important:** Azure role assignments require the identity's **service principal object ID** (or managed identity principal ID), not the app registration's client ID. The client ID and object ID are different identifiers.

## 3. Choose an identity model

Azure DevOps supports Workload Identity Federation with either an app registration or a user-assigned managed identity.

| Option | Good fit when | Notes |
|---|---|---|
| App registration | The organization manages application identities in Microsoft Entra ID | A service principal is created in the tenant; use its object ID for Azure RBAC |
| User-assigned managed identity | The organization prefers managed identities and has permission to manage federated credentials | The identity can be reused by approved workloads; it is not tied to one VM |

For this learning exercise, use an **app registration with WIF** if you have permission to create and manage app registrations. If your organization standardizes on user-assigned managed identities, follow the managed-identity path in Microsoft's documentation instead.

Do not create both identities just to complete the exercise. Select one identity model and keep its client/principal identifiers consistent throughout the setup.

## 4. Prerequisites and permissions

Before starting, confirm that you have:

### Azure DevOps permissions
- Permission to create an Azure Resource Manager service connection in the project.
- Permission to manage and verify the service connection.
- Permission to authorize the intended pipeline to use the connection.

### Microsoft Entra permissions
- Permission to create an app registration, or an existing app registration whose federated credentials you can manage.
- Permission to add a federated credential to the app registration.
- Access to the tenant ID, client ID and service principal object ID.

### Azure subscription and Key Vault permissions
- The target subscription and Key Vault are available.
- An administrator can assign the pipeline identity the **Key Vault Secrets User** role at the Key Vault scope.
- The identity that creates the role assignment has permission to assign Azure roles at that scope.

Azure DevOps service connection administration, Microsoft Entra federated credential management and Azure RBAC role assignment are separate permissions. Having one does not automatically grant the others.

## 5. Create the app registration

If you are using an app registration and do not already have one:

1. Open the Azure portal.
2. Search for **App registrations**.
3. Select **New registration**.
4. Enter a clear name, for example `ado-kv-read-secrets`.
5. Select the supported account type required by your organization (normally single tenant for this project).
6. Select **Register**.
7. Record the following values from the Overview page:
   - Application (client) ID
   - Directory (tenant) ID

The app registration is the application definition. Its corresponding service principal is the identity instance in the tenant.

Do not create a client secret. WIF is being used so the pipeline can authenticate without storing a long-lived application secret.

If the app registration already exists, verify that it is in the intended tenant and that you can manage its federated credentials.

## 6. Create the Azure Resource Manager service connection

In your Azure DevOps project:

1. Open **Project settings → Pipelines → Service connections**.
2. Select **New service connection**.
3. Select **Azure Resource Manager**.
4. Choose **Workload identity federation**.
5. Choose the app registration / automatic configuration option if it is available and suitable for your permissions. If using an existing app registration, select the manual or existing identity option shown in your organization.
6. Select the intended Azure environment and tenant.
7. Select the required subscription and scope for the service connection.
8. Give the connection a descriptive name, for example:

```text
sc-keyvault-wif
```

9. Review the identity and scope details shown by the wizard.
10. If the wizard offers **Grant access permission to all pipelines**, leave it disabled. Authorize only the pipeline that needs this connection.
11. Complete the wizard if using automatic setup, or save the connection as a draft if the manual process requires adding a federated credential first.

The exact wizard screens can vary depending on the selected identity type and whether automatic or manual configuration is used. Follow the values generated by the current Azure DevOps UI rather than copying issuer or subject values from another organization.

## 7. Configure the federated credential

For a manual app registration setup:

1. In Azure DevOps, open the draft service connection.
2. Copy the generated **Issuer**, **Subject identifier** and **Audience** values shown for that connection.
3. In the Azure portal, open **Microsoft Entra ID → App registrations**.
4. Open the app registration used by the service connection.
5. Go to **Certificates & secrets → Federated credentials**.
6. Select **Add credential**.
7. Choose the workload identity federation scenario for the external issuer / Azure DevOps configuration.
8. Enter the exact issuer, subject and audience values copied from Azure DevOps.
9. Give the credential a recognizable name, then save it.
10. Return to the draft service connection and finish the setup.

For a user-assigned managed identity, open the managed identity and add the federated credential under its **Federated credentials** settings. The identity owner must have permission to manage federated credentials on that identity.

### Why exact matching matters

Entra ID validates the token's issuer, subject and audience against the federated credential. A mismatch can prevent token exchange even if the app registration, service connection and Azure subscription are otherwise correct.

For new WIF service connections in Azure public cloud, Microsoft is standardizing on the Microsoft Entra issuer. The issuer commonly has this shape:

```text
https://login.microsoftonline.com/<tenant-id>/v2.0
```

The subject is specific to the organization and service connection. Do not construct it from memory; copy the exact subject identifier from the service connection wizard.

## 8. Assign the minimum Key Vault permission

The pipeline only needs to read secret values for the next stage of this project.

Assign this role:

**Key Vault Secrets User**

Scope the assignment to the specific Key Vault created in Day 09.

In the Azure portal:

1. Open the target Key Vault.
2. Select **Access control (IAM)**.
3. Select **Add → Add role assignment**.
4. Choose **Key Vault Secrets User**.
5. Select the service principal created for the app registration (or the user-assigned managed identity).
6. Confirm that the selected principal is the correct identity.
7. Review and assign the role.

Use the **service principal object ID** or managed identity principal ID when identifying the principal. Do not paste the app registration client ID into a field that expects an object ID.

The Key Vault Secrets User role allows reading secret contents. It does not grant broad permission to administer the vault or manage its configuration.

Do not assign subscription-wide Contributor or Owner to the pipeline identity just to retrieve secrets.

## 9. Authorize only the required pipeline

A service connection is a protected Azure DevOps resource.

1. Open **Project settings → Pipelines → Service connections**.
2. Select `sc-keyvault-wif`.
3. Open its security or pipeline permissions settings.
4. Keep access restricted.
5. Authorize only the pipeline that will use the connection.
6. Review which users and groups can administer or use the service connection.

Do not enable unrestricted access to all pipelines as a convenience. A pipeline that can use the service connection can act with the Azure permissions granted to its identity.

Also protect the repository's main branch and pipeline YAML changes. A person who can change trusted pipeline code may be able to change how an authorized identity is used.

## 10. Verify the configuration

Before moving to the YAML integration, verify each layer separately.

### Identity and federation
- [ ] The app registration or managed identity is in the intended tenant.
- [ ] The service connection references the intended identity.
- [ ] The federated credential has the exact issuer, subject and audience generated for this connection.
- [ ] The service connection verification succeeds.
- [ ] No client secret has been added to YAML or pipeline variables.

### Authorization
- [ ] The Key Vault uses Azure RBAC authorization.
- [ ] The correct service principal / managed identity is selected.
- [ ] Key Vault Secrets User is assigned at the intended vault scope.
- [ ] No broader role has been granted unnecessarily.

### Azure DevOps security
- [ ] The intended pipeline is authorized to use the connection.
- [ ] Unrestricted access to all pipelines is disabled.
- [ ] Service connection administration is limited to trusted maintainers.

### Network readiness
- [ ] The pipeline will use the self-hosted agent pool from Day 10.
- [ ] The agent can resolve the Key Vault hostname to the private endpoint IP.
- [ ] The agent can reach the private endpoint over HTTPS (TCP 443).

A service connection's successful verification confirms its authentication and configured Azure scope; it does not prove that the pipeline agent can reach a private Key Vault. Network connectivity must be tested from the actual agent.

## 11. Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| Service connection verification fails | Incorrect identity or incomplete federation | Tenant ID, client ID, issuer, subject and audience |
| No matching federated identity record | Issuer or subject does not exactly match | Copy the values from the current service connection wizard and compare with the federated credential |
| Token exchange fails | Federated credential missing or incorrect | Confirm the credential is saved on the identity used by the connection |
| AADSTS700223 or AADSTS700238 | WIF may be disabled by tenant policy | Check Microsoft Entra tenant policy with the identity administrator |
| Service connection cannot be created | Insufficient Azure DevOps or Entra permissions | Check service connection administration and app registration permissions separately |
| Key Vault returns 403 | Missing or incorrect data-plane role | Check Key Vault Secrets User, principal object ID and vault scope |
| Role assignment is not immediately effective | RBAC propagation delay | Confirm the assignment and allow time for propagation |
| Pipeline says service connection is not authorized | Pipeline has not been granted access | Authorize the intended pipeline on the service connection |
| Authentication succeeds but Key Vault request times out | Private network path is missing | Check agent pool, DNS, route, firewall and TCP 443 |

Troubleshoot in this order: **federation → service connection verification → RBAC → pipeline authorization → private network path**.

## 12. Security checklist

- Use WIF instead of a long-lived client secret.
- Prefer the current Microsoft Entra issuer for new WIF service connections in Azure public cloud.
- Keep issuer, subject and audience values specific to the intended service connection.
- Use a dedicated identity for the pipeline's Key Vault access.
- Assign Key Vault Secrets User only at the required vault scope.
- Do not grant subscription-wide Contributor or Owner for secret retrieval.
- Authorize only the required pipeline to use the service connection.
- Protect main branch and pipeline YAML changes.
- Never print tokens, client secrets or retrieved secret values.
- Keep self-hosted agents patched and restrict who can administer the agent pool.
- Review identity role assignments and service connection permissions periodically.

## 13. What comes next?

**Day 12:** Add the `AzureKeyVault@2` task to a YAML pipeline and use the service connection to retrieve selected secrets.

**Day 13:** Safely consume the retrieved secret variables in later pipeline tasks without exposing them in logs.

**Day 14:** Troubleshoot the complete flow and document production hardening.

## Official references

- [Set a Resource Manager workload identity service connection](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/configure-workload-identity)
- [Use an Azure Resource Manager service connection](https://learn.microsoft.com/en-us/azure/devops/pipelines/library/connect-to-azure)
- [Troubleshoot workload identity service connections](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/troubleshoot-workload-identity)
- [Convert service connections to the Microsoft Entra issuer](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/convert-service-connections)
- [Azure Key Vault RBAC guide](https://learn.microsoft.com/en-us/azure/key-vault/general/rbac-guide)
- [Azure Key Vault access from Azure Pipelines](https://learn.microsoft.com/en-us/azure/devops/pipelines/release/key-vault-access)

---

**Day 11: Azure DevOps Workload Identity Federation service connection**
