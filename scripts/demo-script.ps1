#Requires -Version 7.4
[CmdletBinding(PositionalBinding = $false)]
param([Parameter(Mandatory)][Alias('Subscription')][string]$SubscriptionId,
      [Alias('Group')][string]$ResourceGroup,
      [ipaddress]$MigrationIpv4)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($MigrationIpv4 -and $MigrationIpv4.AddressFamily -ne 'InterNetwork') {
    throw 'MigrationIpv4 must be an IPv4 address.'
}
Set-Location (Split-Path -Parent $PSScriptRoot)
if (!(Test-Path -LiteralPath 'src/QuizArena.AppHost/AzureDeployment.cs')) {
    throw 'Web-3-Final-Project needs the #193 Azure deployment changes before running this rehearsal.'
}
foreach ($command in 'az','aspire','docker','dotnet','git','node','npm.cmd','sqlcmd') {
    Get-Command $command | Out-Null
}
if (git status --porcelain --untracked-files=no) { throw 'Build from a clean tracked Git revision.' }
az account set --subscription $SubscriptionId
az account show --query '{name:name,id:id}' -o table

$Suffix = [guid]::NewGuid().ToString('N').Substring(0, 12)
$group = if ($ResourceGroup) { $ResourceGroup } else { "quizarena-rehearsal-$Suffix" }
if ((az group exists --name $group -o tsv) -eq 'true') {
    throw "Resource group '$group' already exists. Supply a fresh name or omit -ResourceGroup."
}
$registry = "qarehearsal$Suffix"
$sqlServer = "qa-rehearsal-$Suffix"
$region = 'westus3'
$sqlAdmin = 'quizdeploy'
$environment = 'quizarena-demo-env'
$services = 'Identity','Statistics','QuestionBank','Lobby','Gameplay','Notification'

# The rehearsal needs one free-tier database per API plus one for Keycloak.
$requiredSqlDatabases = $services.Count + 1
$freeSqlLimit = 10
$freeSqlInUse = 0
$sqlServers = az sql server list --query '[].{name:name,group:resourceGroup}' -o json | ConvertFrom-Json
foreach ($existingServer in $sqlServers) {
    $freeDatabases = az sql db list -g $existingServer.group -s $existingServer.name `
        --query '[?useFreeLimit==`true`].name' -o json | ConvertFrom-Json
    if ($null -ne $freeDatabases) { $freeSqlInUse += @($freeDatabases).Count }
}
if (($freeSqlInUse + $requiredSqlDatabases) -gt $freeSqlLimit) {
    throw "This subscription already has $freeSqlInUse free-tier Azure SQL databases. The rehearsal needs $requiredSqlDatabases of the $freeSqlLimit slots. Free up slots or use another subscription."
}

# 1. Build and push six commit-tagged API images.
./scripts/build-service-images.ps1
az group create -n $group -l $region -o none
Write-Host "Rehearsal resource group: $group"
Write-Host "Teardown command: az group delete --subscription $SubscriptionId --name $group --yes"
az acr create -g $group -n $registry -l $region --sku Basic --role-assignment-mode rbac -o none

az acr login --name $registry
if ($LASTEXITCODE -ne 0) { throw 'ACR login failed.' }
$loginServer = az acr show --name $registry --query loginServer --output tsv
if ($LASTEXITCODE -ne 0 -or !$loginServer) { throw 'Could not resolve the ACR login server.' }
$revision = git rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw 'Could not resolve the Git revision.' }
foreach ($service in ($services | ForEach-Object { $_.ToLowerInvariant() })) {
    $localImage = "quizarena/${service}:$revision"
    $remoteImage = "$loginServer/$localImage"
    docker tag $localImage $remoteImage
    if ($LASTEXITCODE -ne 0) { throw "Could not tag $localImage." }
    docker push $remoteImage
    if ($LASTEXITCODE -ne 0) { throw "Could not push $remoteImage." }
    az acr repository show --name $registry --image $localImage --query digest --output tsv
    if ($LASTEXITCODE -ne 0) { throw "Could not verify $remoteImage." }
}

# 2. Generate credentials for this disposable rehearsal and provision Azure.
$secretNames = 'AZURE_SQL_ADMIN_PASSWORD','KEYCLOAK_DATABASE_PASSWORD',
    'KC_BOOTSTRAP_ADMIN_PASSWORD','QUIZARENA_GAMEPLAY_CLIENT_SECRET','QUIZARENA_DEMO_PASSWORD'
foreach ($name in $services) {
    $key = if ($name -eq 'QuestionBank') { 'QUESTION_BANK' } else { $name.ToUpperInvariant() }
    $secretNames += "QUIZARENA_$($key)_RUNTIME_PASSWORD"
}
foreach ($name in $secretNames) {
    $password = 'Qa9!' + [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(20))
    [Environment]::SetEnvironmentVariable($name, $password, 'Process')
}

foreach ($provider in 'Microsoft.App','Microsoft.Sql','Microsoft.Network','Microsoft.ManagedIdentity') {
    az provider register --namespace $provider --wait
    if ($LASTEXITCODE) { throw "Could not register $provider." }
}

az sql server create -g $group -n $sqlServer -l $region -u $sqlAdmin `
    -p $env:AZURE_SQL_ADMIN_PASSWORD --minimal-tls-version 1.2
if ($LASTEXITCODE) { throw 'SQL server creation failed.' }
foreach ($name in ($services + 'Keycloak')) {
    $database = "QuizArena${name}Db"
    Write-Host "Provisioning $database on $sqlServer"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $result = & {
            $PSNativeCommandUseErrorActionPreference = $false
            az sql db create -g $group -s $sqlServer -n $database --edition GeneralPurpose `
                --compute-model Serverless --family Gen5 --capacity 1 --use-free-limit `
                --free-limit-exhaustion-behavior AutoPause --output none 2>&1
        }
        if ($LASTEXITCODE -eq 0) { break }

        $details = $result | Out-String
        if ($attempt -eq 3 -or $details -notmatch '(?m)^\s*(?:ERROR:\s*)?(?:\(InternalServerError\)|Code:\s*InternalServerError\b)') {
            throw "Azure SQL could not provision $database on $sqlServer in $group. $details"
        }

        $delay = 15 * $attempt
        Write-Warning "Azure returned InternalServerError for $database on attempt $attempt. Retrying in $delay seconds. $details"
        Start-Sleep -Seconds $delay
    }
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

# 3. Create SQL users and apply EF migrations.

$sqlHost = "$sqlServer.database.windows.net"
if (!$MigrationIpv4) {
    try {
        $response = Invoke-RestMethod 'https://api.ipify.org?format=json' -TimeoutSec 10
        $MigrationIpv4 = [ipaddress]::Parse($response.ip)
        if ($MigrationIpv4.AddressFamily -ne 'InterNetwork') { throw 'Expected an IPv4 address.' }
    } catch {
        throw "Could not detect the migration workstation's public IPv4 address. Pass -MigrationIpv4 explicitly. $($_.Exception.Message)"
    }
}
$migrationAddress = $MigrationIpv4.IPAddressToString
$env:SQLCMDPASSWORD = $env:AZURE_SQL_ADMIN_PASSWORD
az sql server firewall-rule create -g $group -s $sqlServer -n quizarena-local-migrations `
    --start-ip-address $migrationAddress --end-ip-address $migrationAddress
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

# 4. Build and deploy Keycloak.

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

$issuer = "$env:KEYCLOAK_URL/realms/quizarena"
$deadline = (Get-Date).AddMinutes(8)
do {
    try {
        $discovery = Invoke-RestMethod "$issuer/.well-known/openid-configuration" -TimeoutSec 15
        if ($discovery.issuer -ceq $issuer) { break }
    } catch {
        Write-Verbose $_.Exception.Message
    }
    if ((Get-Date) -ge $deadline) { throw 'Keycloak realm discovery did not become ready.' }
    Start-Sleep -Seconds 5
} while ($true)
node infra/oidc/provision-demo-users.mjs

# 5. Use Aspire to deploy the APIs and frontend, then register the new client origin.
$env:Azure__SubscriptionId = $SubscriptionId
$env:Azure__ResourceGroup = $group
$env:Azure__Location = $region
$env:Azure__AllowResourceGroupCreation = 'false'
$env:QuizArenaAzure__RegistryName = $registry
$env:QuizArenaAzure__RegistryResourceGroup = $group
$env:QuizArenaAzure__RegistryLoginServer = $server
$env:QuizArenaAzure__EnvironmentName = $environment
$env:QuizArenaAzure__EnvironmentResourceGroup = $group
$env:QuizArenaAzure__KeycloakUrl = $env:KEYCLOAK_URL
$env:QuizArenaAzure__ApiImageTag = $revision
foreach ($name in $services) {
    $service = $name.ToLowerInvariant()
    $key = if ($name -eq 'QuestionBank') { 'QUESTION_BANK' } else { $name.ToUpperInvariant() }
    $connection = [System.Data.Common.DbConnectionStringBuilder]::new()
    $connection['Server'] = "tcp:$sqlHost,1433"
    $connection['Database'] = "QuizArena$($name)Db"
    $connection['User ID'] = "qa_$service"
    $connection['Password'] = [Environment]::GetEnvironmentVariable("QUIZARENA_$($key)_RUNTIME_PASSWORD")
    $connection['Encrypt'] = 'True'
    $connection['TrustServerCertificate'] = 'False'
    [Environment]::SetEnvironmentVariable("Parameters__$service-database", $connection.ConnectionString, 'Process')
}
[Environment]::SetEnvironmentVariable('Parameters__gameplay-client-secret', $env:QUIZARENA_GAMEPLAY_CLIENT_SECRET, 'Process')
aspire deploy --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj --non-interactive

$clientHost = az containerapp show -g $group -n client --query properties.configuration.ingress.fqdn -o tsv
if ($LASTEXITCODE -or !$clientHost) { throw 'The deployed client hostname was not found.' }
$env:QUIZARENA_CLIENT_URL = "https://$clientHost"
node infra/oidc/configure-deployed-client.mjs

# 6. Verify the Azure apps, public proxy, and the two-player browser journey.
az containerapp list -g $group --query '[].{name:name,status:properties.runningStatus,revision:properties.latestReadyRevisionName}' -o table
foreach ($name in $services) {
    $service = $name.ToLowerInvariant()
    $image = az containerapp show -g $group -n $service --query 'properties.template.containers[0].image' -o tsv
    if ($image -ne "$server/quizarena/$($service):$revision") { throw "Unexpected image for $service." }
    $response = Invoke-WebRequest "$env:QUIZARENA_CLIENT_URL/services/$service/health" -TimeoutSec 120
    if ($response.StatusCode -ne 200) { throw "Health check failed for $service." }
    Write-Host "HTTP 200  $service"
}
$profile = Invoke-WebRequest "$env:QUIZARENA_CLIENT_URL/services/identity/api/users/me" -SkipHttpErrorCheck -TimeoutSec 30
if ($profile.StatusCode -ne 401) { throw "Expected anonymous profile HTTP 401, got $($profile.StatusCode)." }
Write-Host 'HTTP 401  anonymous profile'
npm.cmd ci --prefix tests/e2e
$env:QUIZARENA_KEYCLOAK_URL = $env:KEYCLOAK_URL
$repo = (Get-Location).Path

$source = Get-Content -LiteralPath "$repo/tests/e2e/ui-journey.mjs" -Raw
$start = $source.IndexOf('const env = ')
$end = $source.IndexOf('const results = ')
$body = $source.Substring(0, $start) + "const env = process.env;`n" + $source.Substring($end)
$body = $body.Replace("'http://localhost:5173/'", "env.QUIZARENA_CLIENT_URL + '/'")
$body = $body.Replace('/localhost:8080\/realms\/quizarena/', "url => url.origin === env.QUIZARENA_KEYCLOAK_URL && url.pathname.startsWith('/realms/quizarena/')")
$body = $body.Replace('/localhost:5173/', "url => url.origin === env.QUIZARENA_CLIENT_URL")
$body = $body.Replace('const page = await context.newPage();', "const page = await context.newPage(); page.setDefaultTimeout(60000);")
$temporary = Join-Path $repo "tests/e2e/ui-journey-azure-$([guid]::NewGuid().ToString('N')).mjs"
New-Item -ItemType Directory -Force "$repo/.run" | Out-Null
try {
    Set-Content -LiteralPath $temporary -Value $body
    node $temporary
} finally {
    Remove-Item -LiteralPath $temporary
}

Write-Host "Demo URL: $env:QUIZARENA_CLIENT_URL"
Write-Host "Rehearsal resource group: $group"

# 7. After the demo, run these commands with the printed resource group.
# az group delete --subscription <subscription-id> --name <rehearsal-resource-group> --yes
# az group exists --subscription <subscription-id> --name <rehearsal-resource-group>
