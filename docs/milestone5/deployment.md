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

### Rebuild the Azure dependencies with the CLI

These commands reproduce the deployed footprint. Start from the solution root, signed in to Azure with the intended subscription selected. Replace the globally unique SQL server name before recreating it if Azure still reserves the original name. The registry already exists in Canada Central. All compute and databases below are in West US 3.

If the demo resource group or registry was deleted, recreate them first. Choose a new globally unique registry name if needed and pass the replacement name, group, and login server to the AppHost as described above. Rebuild and push the six API images before deploying to a fresh registry.

```powershell
az group create --name quizarena --location canadacentral
az acr create --resource-group quizarena --name '<registry-name>' --location canadacentral --sku Basic
```

Provide `AZURE_SQL_ADMIN_PASSWORD`, `KEYCLOAK_DATABASE_PASSWORD`, `KC_BOOTSTRAP_ADMIN_PASSWORD`, `QUIZARENA_GAMEPLAY_CLIENT_SECRET`, and `QUIZARENA_DEMO_PASSWORD` from your local secret store. Use a distinct generated password for every role. The six API runtime passwords in the next section are also distinct.

```powershell
$group = 'quizarena'
$region = 'westus3'
$registry = 'quizarenaregistry'
$sqlServer = '<unique SQL logical server name>'
$sqlAdmin = 'quizdeploy'
$environment = 'quizarena-demo-env'
$services = 'Identity','Statistics','QuestionBank','Lobby','Gameplay','Notification'

foreach ($provider in 'Microsoft.App','Microsoft.Sql','Microsoft.Network','Microsoft.ManagedIdentity') {
    az provider register --namespace $provider --wait
    if ($LASTEXITCODE) { throw "Could not register $provider." }
}

az sql server create -g $group -n $sqlServer -l $region -u $sqlAdmin `
    -p $env:AZURE_SQL_ADMIN_PASSWORD --minimal-tls-version 1.2
if ($LASTEXITCODE) { throw 'SQL server creation failed.' }
foreach ($name in ($services + 'Keycloak')) {
    az sql db create -g $group -s $sqlServer -n "QuizArena${name}Db" --edition GeneralPurpose `
        --compute-model Serverless --family Gen5 --capacity 1 --use-free-limit `
        --free-limit-exhaustion-behavior AutoPause
    if ($LASTEXITCODE) { throw "Database creation failed for $name." }
}

az network vnet create -g $group -n quizarena-demo-vnet -l $region --address-prefixes 10.42.0.0/16
$subnet = az network vnet subnet create -g $group --vnet-name quizarena-demo-vnet -n containerapps `
    --address-prefixes 10.42.1.0/24 --delegations Microsoft.App/environments `
    --service-endpoints Microsoft.Sql --query id -o tsv
if ($LASTEXITCODE -or !$subnet) { throw 'Container Apps subnet creation failed.' }
az sql server vnet-rule create -g $group -s $sqlServer -n quizarena-containerapps --subnet $subnet
if ($LASTEXITCODE) { throw 'SQL subnet rule creation failed.' }
az containerapp env create -g $group -n $environment -l $region `
    --infrastructure-subnet-resource-id $subnet --enable-workload-profiles true `
    --logs-destination none --enable-peer-to-peer-encryption true
if ($LASTEXITCODE) { throw 'Container Apps environment creation failed.' }
```

#### Create database users and apply migrations

Set `QUIZARENA_<SERVICE>_RUNTIME_PASSWORD` for each service, using `QUESTION_BANK` for QuestionBank. Set `$migrationIpv4` to the public IPv4 of the machine actually running EF. Only that IP is added temporarily. The migration job uses the SQL admin credential and each deployed API uses its scoped runtime account.

```powershell
$migrationIpv4 = '<migration workstation public IPv4>'
$sqlHost = "$sqlServer.database.windows.net"
$env:SQLCMDPASSWORD = $env:AZURE_SQL_ADMIN_PASSWORD
az sql server firewall-rule create -g $group -s $sqlServer -n quizarena-local-migrations `
    --start-ip-address $migrationIpv4 --end-ip-address $migrationIpv4
if ($LASTEXITCODE) { throw 'Temporary SQL firewall rule creation failed.' }
try {
    dotnet restore QuizArena.sln
    if ($LASTEXITCODE) { throw 'Solution restore failed.' }
    dotnet tool restore
    if ($LASTEXITCODE) { throw 'EF tool restore failed.' }

    foreach ($name in ($services + 'Keycloak')) {
        $database = "QuizArena${name}Db"
        $user = "qa_$($name.ToLowerInvariant())"
        $key = if ($name -eq 'QuestionBank') { 'QUESTION_BANK' } else { $name.ToUpperInvariant() }
        $password = if ($name -eq 'Keycloak') { $env:KEYCLOAK_DATABASE_PASSWORD } else {
            [Environment]::GetEnvironmentVariable("QUIZARENA_${key}_RUNTIME_PASSWORD")
        }
        if (!$password) { throw "Set the runtime database password for $name." }
        $roles = if ($name -eq 'Keycloak') { 'db_owner' } else { 'db_datareader','db_datawriter' }
        $grants = ($roles | ForEach-Object {
            "IF IS_ROLEMEMBER(N'$_', N'$user') = 0 ALTER ROLE [$_] ADD MEMBER [$user];"
        }) -join [Environment]::NewLine
        @"
IF DATABASE_PRINCIPAL_ID(N'$user') IS NULL
    CREATE USER [$user] WITH PASSWORD = '$($password.Replace("'", "''"))', DEFAULT_SCHEMA = dbo;
$grants
GO
"@ | sqlcmd -S "tcp:${sqlHost},1433" -d $database -U $sqlAdmin -b
        if ($LASTEXITCODE) { throw "Could not configure the user for $database." }
        if ($name -eq 'Keycloak') { continue }

        $variable = "QUIZARENA_${key}_CONNECTION"
        $connection = [System.Data.Common.DbConnectionStringBuilder]::new()
        $connection['Server'] = "tcp:${sqlHost},1433"
        $connection['Database'] = $database
        $connection['User ID'] = $sqlAdmin
        $connection['Password'] = $env:AZURE_SQL_ADMIN_PASSWORD
        $connection['Encrypt'] = 'True'
        $connection['TrustServerCertificate'] = 'False'
        [Environment]::SetEnvironmentVariable($variable, $connection.ConnectionString, 'Process')
        try {
            dotnet tool run dotnet-ef database update --project "src/QuizArena.$name.Data" `
                --startup-project "src/QuizArena.$name.Api" --context "${name}DbContext"
            if ($LASTEXITCODE) { throw "Migration failed for $database." }
            sqlcmd -S "tcp:${sqlHost},1433" -d $database -U $sqlAdmin -b `
                -Q 'SELECT MigrationId FROM dbo.__EFMigrationsHistory ORDER BY MigrationId;'
            if ($LASTEXITCODE) { throw "Could not read migration history for $database." }
        } finally {
            [Environment]::SetEnvironmentVariable($variable, $null, 'Process')
        }
    }
} finally {
    Remove-Item Env:SQLCMDPASSWORD -ErrorAction SilentlyContinue
    az sql server firewall-rule delete -g $group -s $sqlServer -n quizarena-local-migrations
}
```

#### Deploy and configure Keycloak

```powershell
az acr login -n $registry
$registryId = az acr show -n $registry --query id -o tsv
$server = az acr show -n $registry --query loginServer -o tsv
$image = "$server/quizarena/keycloak:26.7.5-azure-realm"
docker build --platform linux/amd64 --tag $image ./infra/oidc
if ($LASTEXITCODE) { throw 'Keycloak build failed.' }
docker push $image
if ($LASTEXITCODE) { throw 'Keycloak push failed.' }

$identity = az identity create -g $group -n quizarena-keycloak-pull -l $region -o json | ConvertFrom-Json
az role assignment create --assignee-object-id $identity.principalId --assignee-principal-type ServicePrincipal `
    --role AcrPull --scope $registryId --query roleDefinitionName -o tsv
if ($LASTEXITCODE) { throw 'Keycloak registry pull assignment failed.' }
$domain = az containerapp env show -g $group -n $environment --query properties.defaultDomain -o tsv
$env:KEYCLOAK_URL = "https://keycloak.$domain"
$env:KC_BOOTSTRAP_ADMIN_USERNAME = 'qa_keycloakadmin'
$jdbc = "jdbc:sqlserver://${sqlHost}:1433;databaseName=QuizArenaKeycloakDb;encrypt=true;trustServerCertificate=false"

az containerapp create -g $group -n keycloak --environment $environment --image $image `
    --registry-server $server --registry-identity $identity.id --user-assigned $identity.id `
    --ingress external --target-port 8080 --cpu 0.5 --memory 1Gi --min-replicas 0 --max-replicas 1 `
    --secrets "database-password=$env:KEYCLOAK_DATABASE_PASSWORD" `
        "bootstrap-password=$env:KC_BOOTSTRAP_ADMIN_PASSWORD" `
        "gameplay-client-secret=$env:QUIZARENA_GAMEPLAY_CLIENT_SECRET" `
    --env-vars KC_DB=mssql "KC_DB_URL=$jdbc" KC_DB_USERNAME=qa_keycloak `
        KC_DB_PASSWORD=secretref:database-password "KC_HOSTNAME=$env:KEYCLOAK_URL" `
        KC_HTTP_ENABLED=true KC_PROXY_HEADERS=xforwarded `
        "KC_BOOTSTRAP_ADMIN_USERNAME=$env:KC_BOOTSTRAP_ADMIN_USERNAME" `
        KC_BOOTSTRAP_ADMIN_PASSWORD=secretref:bootstrap-password `
        QUIZARENA_GAMEPLAY_CLIENT_SECRET=secretref:gameplay-client-secret `
    --query properties.configuration.ingress.fqdn -o tsv
if ($LASTEXITCODE) { throw 'Keycloak deployment failed.' }
```

Once the realm discovery endpoint responds, run `node infra/oidc/provision-demo-users.mjs`. Deploy the AppHost with the six runtime accounts above, each connection string pointing to its own database, and the same Gameplay secret used for Keycloak. Then register the deployed client hostname and its exact callback and post-logout paths:

```powershell
$clientHost = az containerapp show -g $group -n client --query properties.configuration.ingress.fqdn -o tsv
if ($LASTEXITCODE -or !$clientHost) { throw 'The deployed client hostname was not found.' }
$env:QUIZARENA_CLIENT_URL = "https://$clientHost"
node infra/oidc/configure-deployed-client.mjs
```

The API startup validation requires one CORS origin. The deployed setting resolves to the public React origin. The browser reaches the APIs through same-origin proxy paths.

The Keycloak admin console shares the public Keycloak host. The demo bootstrap password was generated separately from other deployment credentials. After setup, create a named permanent admin if continued administration is needed, verify that account can sign in, and remove the temporary bootstrap account. Keep the teardown tracked in [#194](https://github.com/JimRashed/Web-3-Final-Project/issues/194).
