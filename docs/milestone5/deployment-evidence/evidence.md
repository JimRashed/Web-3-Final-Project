## Milestone 5 evidence checklist

Replace the angle-bracket placeholders with actual results or links to evidence. Note any failed or pending check. Record secret names or references only and redact credentials, tokens, and connection strings from pasted output.

### #192 · Publish the six API images to ACR

- [x] Verified the Basic registry `QuizArenaRegistry`, login server `quizarenaregistry.azurecr.io`, resource group `quizarena`, and region `Canada Central` in Azure.
- [x] Source commit `8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8`. ACR recorded the six tags on December 5, 2026 from 6:45:07 to 6:45:33 p.m. EST (23:45:07 to 23:45:33 UTC).
- [x] Queried all six tags in ACR. Every digest matched the [saved push output](deployment%20command%20raw%20output.txt).
- [x] Inspected the six matching local images under their registry tags. Each had the expected OCI revision label and only the base `appsettings.json` in `/app`, with no populated connection strings or machine-client secret and no `.env*` or `secrets.json` files under `/app`.
- [x] The [PowerShell transcript](deployment%20command%20raw%20output.txt) records the build script invocation, tag and push commands, and digest lookups. The follow-up verification command is below.

| Service | Full registry image reference | ACR digest |
| --- | --- | --- |
| Identity | `quizarenaregistry.azurecr.io/quizarena/identity:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:0b7ba2fdd0f986036054c4436018f9465153b7e336136cfb72e14a0a37f094ed` |
| Statistics | `quizarenaregistry.azurecr.io/quizarena/statistics:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:a28f274af09020cb57d55a7c4d8b0c72ecee10e4822c281aa143b795322c2211` |
| QuestionBank | `quizarenaregistry.azurecr.io/quizarena/questionbank:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:b9372ec2844ad35c7ef87ae64d4f84856ed62a75fec288bece93564787a2ee00` |
| Lobby | `quizarenaregistry.azurecr.io/quizarena/lobby:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:430c1bd34db373c64a6b8bc8fc5bee679b044e6fa69a34a7f39664c3130ae801` |
| Gameplay | `quizarenaregistry.azurecr.io/quizarena/gameplay:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:14fc2a7986085738dd6a259d47a542f141a9bf475a62c121374c9458e7beb28f` |
| Notification | `quizarenaregistry.azurecr.io/quizarena/notification:8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8` | `sha256:ff86951ff07fd972ecc18f67e114274687a9bcd4a7f9c77d56c7dc3156dcac6e` |

Follow-up digest and timestamp verification:

```powershell
$tag = '8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8'
foreach ($service in 'identity','statistics','questionbank','lobby','gameplay','notification') {
    az acr repository show -n quizarenaregistry --image "quizarena/${service}:$tag" --query '{digest:digest,created:createdTime,updated:lastUpdateTime}' -o json
}
```

### #193 · Deploy and verify Azure Container Apps

On December 5, 2026, Azure SQL was provisioned in West US 3 because new SQL servers were unavailable in Canada Central. The Basic registry remains in Canada Central. SQL logical server `quizarena-sql-westus3-11374736` has seven databases. All seven use the free limit with auto-pause. SQL ingress is restricted to the Container Apps subnet. The temporary migration firewall rule was removed.

All six API database migrations were applied and independently verified by matching the IDs in each Azure SQL `__EFMigrationsHistory` table with the source. The dedicated `QuizArenaKeycloakDb` is separate from the six API databases.

- [x] Deployed to resource group `quizarena`, environment `quizarena-demo-env`, region `West US 3`, on December 5, 2026. The successful routing deployment started at 7:36 p.m. EST (December 6 at 00:36 UTC).
- [x] Used the Azure CLI for the SQL server, databases, networking, environment, and Keycloak. Used `aspire deploy` for the API apps and frontend so the AppHost model defined the applications, ingress, readiness probes, and registry access.
- [x] Confirmed Azure external ingress is enabled for the React client and Keycloak only. The frontend forwards the browser's API routes to internal Container Apps. The environment has Azure-managed peer-to-peer encryption enabled, and public ingress requires HTTPS.
- [x] Azure reported all eight apps running. The frontend's public HTTPS route returned HTTP 200 for all six proxied `/health` checks. The API databases and deployed image references were verified.
- [x] Both demo users signed in through Keycloak over HTTPS in separate fresh browser contexts and returned to the deployed React frontend.
- [x] The two-player browser journey passed 11 of 11 checks. The host created a lobby, the guest joined, and the host started the match. The guest opened it from the Notification event. Both answered all five rounds, saw consistent results, and found the match in Statistics history. No HTTP 5xx responses occurred during the run. Match ID `8e9ce5ec-82aa-4d26-92d9-72981815858c`.
- [x] Anonymous profile request through the public frontend. Expected HTTP 401 because the profile requires a user token. Observed HTTP 401 from `/services/identity/api/users/me`.
- [x] Credentials are in Container App secrets. Each API uses `connectionstrings--defaultconnection`; Gameplay also uses `authentication--machineclientsecret`. Keycloak uses `database-password`, `bootstrap-password`, and `gameplay-client-secret`.
- [ ] Demo resources are still running. After the demo, delete the dedicated `quizarena` resource group with `az group delete --name quizarena --yes` if the registry and its other resources can also be removed. Record the cleanup date or instructor-approved retention.

| Resource                    | HTTPS URL or internal hostname | Ingress                         | Azure health or check result |
| --------------------------- | ------------------------------ | ------------------------------- | ---------------------------- |
| React client | [Application URL](https://client.politesky-66889eab.westus3.azurecontainerapps.io/) | External HTTPS | Running and browser sign-in verified |
| Keycloak | [Realm discovery](https://keycloak.politesky-66889eab.westus3.azurecontainerapps.io/realms/quizarena/.well-known/openid-configuration) | External HTTPS | HTTP 200, issuer verified, and `player-a` and `player-b` provisioned |
| Azure SQL | `quizarena-sql-westus3-11374736.database.windows.net` | Firewall restricted to deployment subnet | Six API databases migrated and separate Keycloak database in use |

The React image is `quizarenaregistry.azurecr.io/client:aspire-deploy-20261206003604`, digest `sha256:813e7e8d5ddc581d2b9094002394cd25c55f61db6734ca712638db93e8923084`. The Keycloak image is `quizarenaregistry.azurecr.io/quizarena/keycloak:26.7.5-azure-realm`, digest `sha256:412af450c60d7c300197bc44d695def4a6b2982f7442e1db2601b2f41b106cde`.

| API          | HTTPS URL or internal hostname | Ingress                  | Deployed digest   | Azure health and HTTPS `/health` | Database migration |
| ------------ | ------------------------------ | ------------------------ | ----------------- | -------------------------------- | ------------------ |
| Identity | `identity.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:0b7ba2fdd0f986036054c4436018f9465153b7e336136cfb72e14a0a37f094ed` | Running, HTTP 200 | 5 migration IDs verified |
| Statistics | `statistics.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:a28f274af09020cb57d55a7c4d8b0c72ecee10e4822c281aa143b795322c2211` | Running, HTTP 200 | 2 migration IDs verified |
| QuestionBank | `questionbank.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:b9372ec2844ad35c7ef87ae64d4f84856ed62a75fec288bece93564787a2ee00` | Running, HTTP 200 | 2 migration IDs verified |
| Lobby | `lobby.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:430c1bd34db373c64a6b8bc8fc5bee679b044e6fa69a34a7f39664c3130ae801` | Running, HTTP 200 | 2 migration IDs verified |
| Gameplay | `gameplay.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:14fc2a7986085738dd6a259d47a542f141a9bf475a62c121374c9458e7beb28f` | Running, HTTP 200 | 3 migration IDs verified |
| Notification | `notification.internal.politesky-66889eab.westus3.azurecontainerapps.io` | Internal | `sha256:ff86951ff07fd972ecc18f67e114274687a9bcd4a7f9c77d56c7dc3156dcac6e` | Running, HTTP 200 | 2 migration IDs verified |

The six digest values match the deployed commit tags in ACR. Each HTTPS check went through the React app at `/services/<service>/health`. The deploy command, run from the #193 worktree with the existing environment and runtime secrets supplied, was:

```powershell
aspire deploy --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj --non-interactive
```

Evidence files include the [successful Aspire deploy output excerpt](aspire-deploy-output.txt) and the [Azure resource and ingress inventory](azure-resource-inventory.txt).

## Verification and quality gates

### Build and tests

The #193 working copy passed the solution build with warnings treated as errors and all **1,971 .NET tests** across 13 test projects on December 5, 2026. The tests used a fresh local SQL Server 2022 Docker container bound to a temporary loopback port. The SQL password was generated locally and passed through the environment. The container was removed after the run.

```powershell
dotnet restore QuizArena.sln
dotnet build QuizArena.sln --no-restore -warnaserror -p:NuGetAudit=false
dotnet test QuizArena.sln --no-build --verbosity normal --logger 'trx;LogFileName=quality-gate.trx'
```

See the [CI workflow](../../../.github/workflows/ci.yml) for the SQL container setup and the `QUIZARENA_TEST_SQLSERVER` environment variable used by the integration tests.

The [local AppHost guide](../apphost.md) records a fresh-volume run on December 5, 2026. All six local APIs returned HTTP 200 from `/health` and `/alive`, and the local cross-service API journey passed 10 of 10 checks. The independent fresh-volume check on [PR #198](https://github.com/JimRashed/Web-3-Final-Project/pull/198#discussion_r4813040228) verified all 16 migrations using a temporary Keycloak image after the Windows bind mount stalled. The local full journey was not rerun from the #193 working copy.

The repository's local composition and demo commands are:

```powershell
aspire run --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj
node --env-file=.env infra/oidc/provision-demo-users.mjs
node tests/e2e/api-journey.mjs
```

### Independent service startup

Each compiled API was launched separately from its project directory with the AppHost stopped for that API. All six returned HTTP 200 from both `/health` and `/alive` on their own temporary loopback listeners. The repeated command pattern was:

```powershell
$env:ASPNETCORE_ENVIRONMENT = 'Development'
$env:DOTNET_ENVIRONMENT = 'Development'
dotnet ./bin/Debug/net10.0/QuizArena.<Service>.Api.dll --urls http://127.0.0.1:<local-port>
curl.exe -i http://127.0.0.1:<local-port>/health
curl.exe -i http://127.0.0.1:<local-port>/alive
```

### Configuration and CI

- The active Azure subscription ID was checked against tracked files and the new AppHost and evidence sources. No matching identifier was found. Azure credentials and production database connection strings are supplied at deployment. The repository still includes password-free LocalDB connection strings for development and tests. If the requirement forbids even those local defaults, that literal condition remains open.
- The [GitHub Actions workflow](../../../.github/workflows/ci.yml) restores, builds with warnings treated as errors, runs the backend suite against job-local SQL Server, and uploads TRX results even on failure. It also runs frontend type-checking, lint, tests, and build. It has no Azure deployment stage. A CI run for the unpushed #193 changes is still pending.
- The deployed HTTPS health checks and the two-player browser journey were run separately from the unit and integration tests. The live browser check used the repository's `tests/e2e/ui-journey.mjs` flow adapted to use the deployed HTTPS origins and the locally protected demo credential.
