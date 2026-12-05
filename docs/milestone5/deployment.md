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

For #193, add the Aspire Azure Container Apps integration and use the existing registry when configuring the Container Apps environment. Aspire's `aspire deploy` can build and push images as part of deployment. If that workflow rebuilds the images, record the deployed digests. Supply database connections, the Gameplay machine-client secret, and other deployment settings at runtime through Container App configuration. Confirm which endpoints the browser needs before enabling external ingress.

After the demo, use `aspire destroy` for resources managed by Aspire or delete the dedicated demo resource group to remove its registry and Container Apps resources.
