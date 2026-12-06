# Publish the QuizArena service images

[Issue #192](https://github.com/JimRashed/Web-3-Final-Project/issues/192) prepares six Linux AMD64 API images for Azure Container Registry (ACR). [Issue #193](https://github.com/JimRashed/Web-3-Final-Project/issues/193) deploys them to Azure Container Apps.

## Build locally

Run from the directory containing `QuizArena.sln` with Windows PowerShell 5.1 or PowerShell 7, the .NET 10 SDK, Git, and Docker running in Linux container mode.

```powershell
./scripts/build-service-images.ps1
```

The script uses Release publish output as the Docker context. It excludes environment-specific app settings and rejects populated connection strings, a populated Gameplay machine-client secret, and local environment or secrets files in the staged output. The images listen on port 8080 and run as the non-root .NET runtime user.

| AppHost service | Image repository |
| --- | --- |
| Identity | `quizarena/identity` |
| Statistics | `quizarena/statistics` |
| QuestionBank | `quizarena/questionbank` |
| Lobby | `quizarena/lobby` |
| Gameplay | `quizarena/gameplay` |
| Notification | `quizarena/notification` |

Each tag and OCI revision label uses the full Git commit SHA. Build the images from the commit you intend to deploy.

The local build from `af04a4d30d115893858037bafffb3facb827837f` produced all six images. Each ran as UID 1654 and returned HTTP 200 from `/health` and `/alive` with placeholder runtime configuration. Inspection found only the base app settings file, with empty connection-string and client-secret values, and no `.env` or `secrets.json` files in the application directory. This check covered container startup and health endpoints.

## Push to Azure Container Registry

Use a Basic registry in the demo resource group and region. Use the registry's actual login server from Azure. The account running these commands needs data-plane push access. For #193, give the Container Apps managed identity pull access in the registry's role assignment mode.

```powershell
$registry = '<ACR resource name>'
az acr login --name $registry
if ($LASTEXITCODE -ne 0) { throw 'ACR login failed.' }
$loginServer = az acr show --name $registry --query loginServer --output tsv
if ($LASTEXITCODE -ne 0 -or !$loginServer) { throw 'Could not resolve the ACR login server.' }
$revision = git rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw 'Could not resolve the Git revision.' }
$services = 'identity', 'statistics', 'questionbank', 'lobby', 'gameplay', 'notification'
foreach ($service in $services) {
    $localImage = "quizarena/${service}:$revision"
    $remoteImage = "$loginServer/$localImage"
    docker tag $localImage $remoteImage
    if ($LASTEXITCODE -ne 0) { throw "Could not tag $localImage." }
    docker push $remoteImage
    if ($LASTEXITCODE -ne 0) { throw "Could not push $remoteImage." }
    az acr repository show --name $registry --image $localImage --query digest --output tsv
    if ($LASTEXITCODE -ne 0) { throw "Could not verify $remoteImage." }
}
```

Record the registry name, commit SHA, and six digests after pushing. This explicit registry-only workflow makes the images available before any Container Apps resources are deployed.

## Deploy and tear down

For #193, the AppHost deploys an Azure Container Apps environment using the existing Basic registry `QuizArenaRegistry` in `quizarena`. It uses the six ACR images tagged `8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8`, builds the React client image, and configures registry pulls with a managed identity. The client has external HTTPS ingress and forwards the browser's API requests under `/services/<service>/` to the six internal apps. The local AppHost remains the entry point for Vite, local SQL Server, and local Keycloak.

### Prepare the deployment dependencies

- Provide an existing Keycloak instance with a public HTTPS origin and the QuizArena `quizarena` realm. Its `quizarena-gameplay` client secret must match the AppHost deployment secret. After Azure assigns the client URL, add that origin and its `/auth/callback` redirect to the `quizarena-client` settings and allow the app's post-logout redirect.
- Provide six reachable SQL Server databases, one per API. Apply migrations from the source revision that built the API images before the demo. Use credentials with schema-change permission for migrations and supply service connection strings to the deployed apps through the secret parameters below. See [database operations](../milestone3/database-operations.md) for the EF commands. Each design-time factory reads its own connection variable, such as `QUIZARENA_IDENTITY_CONNECTION` and `QUIZARENA_QUESTION_BANK_CONNECTION`. Set them explicitly for the Azure migration so EF targets the deployed databases.
- Use an Azure account with permission to provision Container Apps, push the client image to ACR, and assign the registry pull role. Register `Microsoft.App` if Azure reports that it is unregistered.

### Deploy from the solution root

```powershell
az account show --query name --output tsv
$env:Azure__SubscriptionId = az account show --query id --output tsv
$env:Azure__ResourceGroup = 'quizarena'
$env:Azure__Location = 'westus3'
$env:QuizArenaAzure__EnvironmentName = 'quizarena-demo-env'
$env:QuizArenaAzure__KeycloakUrl = 'https://<keycloak-host>'
aspire deploy --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj
```

Supply these seven secret parameters in Aspire's interactive prompts or through `Parameters__<name>` environment variables provided by a secret store:

- `identity-database`, `statistics-database`, `questionbank-database`, `lobby-database`, `gameplay-database`, and `notification-database`
- `gameplay-client-secret`

The frontend build receives only the public Keycloak origin. To target another existing registry, set `QuizArenaAzure__RegistryName`, `QuizArenaAzure__RegistryResourceGroup`, and `QuizArenaAzure__RegistryLoginServer` together. Set `QuizArenaAzure__ApiImageTag` when deploying a different set of six published API images.

If the Azure CLI created a Container Apps environment for Keycloak, set `QuizArenaAzure__EnvironmentName` before deploying to put the frontend and APIs in that same environment. `QuizArenaAzure__EnvironmentResourceGroup` defaults to the registry resource group. The current demo environment is `quizarena-demo-env` in West US 3, so use `westus3` for `Azure__Location` with that environment.

Enable Azure-managed peer-to-peer encryption on the environment before deploying. The frontend uses private HTTP ingress names for API routing within that encrypted environment. Public client and Keycloak routes use HTTPS.

```powershell
az containerapp env update -g quizarena -n quizarena-demo-env --enable-peer-to-peer-encryption true
```

The Keycloak realm image can be built from `infra/oidc/Dockerfile`. The published image in the demo registry is `quizarenaregistry.azurecr.io/quizarena/keycloak:26.7.5-azure-realm`, which starts Keycloak and imports the QuizArena realm. Use `KC_DB=mssql` with the dedicated `QuizArenaKeycloakDb` database, and configure its database and bootstrap credentials as runtime secrets.

Open the `client` Container App's HTTPS application URL. Verify each API via `https://<client-host>/services/<service>/health`, then verify HTTPS sign-in and the two-player demo. Record the deployed digests, health and migration results, and observed demo behavior in the Milestone 5 evidence checklist.

After the demo, use `aspire destroy` for resources managed by Aspire or delete the dedicated demo resource group to remove its registry and Container Apps resources.
