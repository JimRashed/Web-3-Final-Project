using Aspire.Hosting.ApplicationModel;
using Azure.Provisioning;
using Azure.Provisioning.AppContainers;
using Azure.Provisioning.Resources;

namespace QuizArena.AppHost;

internal static class AzureDeployment
{
    private static readonly string[] Services =
        ["identity", "statistics", "questionbank", "lobby", "gameplay", "notification"];

    public static void Configure(IDistributedApplicationBuilder builder)
    {
        var settings = builder.Configuration.GetSection("QuizArenaAzure");
        var registryName = settings["RegistryName"] ?? "QuizArenaRegistry";
        var registryGroup = settings["RegistryResourceGroup"] ?? "quizarena";
        var registryServer = settings["RegistryLoginServer"] ?? "quizarenaregistry.azurecr.io";
        // Default to the verified demo images. Set QuizArenaAzure__ApiImageTag for a new image set.
        var imageTag = settings["ApiImageTag"] ?? "8a0683073b5c7660eebbf6c5f7cd03cdc9810cf8";
        var keycloakUrl = settings["KeycloakUrl"];
        if (!Uri.TryCreate(keycloakUrl, UriKind.Absolute, out var keycloak) ||
            keycloak.Scheme != Uri.UriSchemeHttps || keycloak.IsLoopback || keycloak.AbsolutePath != "/" ||
            keycloak.UserInfo.Length != 0 || keycloak.Query.Length != 0 || keycloak.Fragment.Length != 0)
        {
            throw new InvalidOperationException("QuizArenaAzure:KeycloakUrl must be the public HTTPS origin of Keycloak.");
        }

        var registry = builder.AddAzureContainerRegistry("registry")
            .PublishAsExisting(registryName, registryGroup);
        var environment = builder.AddAzureContainerAppEnvironment("aca-env").WithAzureContainerRegistry(registry);
        if (settings["EnvironmentName"] is { Length: > 0 } environmentName)
        {
            var name = builder.AddParameter("existing-environment-name", environmentName, publishValueAsDefault: true);
            var group = builder.AddParameter("existing-environment-group",
                settings["EnvironmentResourceGroup"] ?? registryGroup, publishValueAsDefault: true);
            environment.AsExisting(name, group);
        }

        var keycloakOrigin = keycloak.GetLeftPart(UriPartial.Authority);
        var client = builder.AddDockerfile("client", "../QuizArena.Client")
            .WithBuildArg("VITE_OIDC_URL", keycloakOrigin)
            .WithEnvironment("QUIZARENA_API_SUFFIX", environment.GetOutput("AZURE_CONTAINER_APPS_ENVIRONMENT_DEFAULT_DOMAIN"))
            .WithHttpEndpoint(targetPort: 8080, name: "http")
            .WithExternalHttpEndpoints()
            .WithHttpProbe(ProbeType.Readiness, "/");

        foreach (var name in Services)
        {
            var connection = builder.AddParameter($"{name}-database", secret: true);
            var api = builder.AddContainer(name, $"quizarena/{name}", imageTag)
                .WithImageRegistry(registryServer)
                .WithHttpEndpoint(targetPort: 8080, name: "http")
                .WithEnvironment("ConnectionStrings__DefaultConnection", connection)
                .WithEnvironment("Authentication__Authority", $"{keycloakOrigin}/realms/quizarena")
                .WithEnvironment("Cors__AllowedOrigins__0", ReferenceExpression.Create($"https://{client.GetEndpoint("http").Property(EndpointProperty.Host)}"))
                .WithHttpProbe(ProbeType.Readiness, "/health")
                .PublishAsAzureContainerApp((infra, app) =>
                {
                    // The private environment provides peer encryption for these internal routes.
                    app.Configuration.Ingress.AllowInsecure = true;
                    // Aspire wires registry auth for images it builds. These API images already exist.
                    var pullIdentity = environment.GetOutput("AZURE_CONTAINER_REGISTRY_MANAGED_IDENTITY_ID")
                        .AsProvisioningParameter(infra);
                    app.Identity.ManagedServiceIdentityType = ManagedServiceIdentityType.UserAssigned;
                    app.Identity.UserAssignedIdentities.Add(
                        "${" + pullIdentity.BicepIdentifier + "}", new UserAssignedIdentityDetails());
                    app.Configuration.Registries.Add(new ContainerAppRegistryCredentials
                    {
                        Server = registryServer,
                        Identity = pullIdentity
                    });
                });

            if (name == "gameplay")
            {
                var gameplaySecret = builder.AddParameter("gameplay-client-secret", secret: true);
                api.WithEnvironment("Authentication__MachineClientSecret", gameplaySecret)
                    .WithEnvironment("ServiceUrls__Lobby", "http://lobby")
                    .WithEnvironment("ServiceUrls__QuestionBank", "http://questionbank")
                    .WithEnvironment("ServiceUrls__Statistics", "http://statistics")
                    .WithEnvironment("ServiceUrls__Notification", "http://notification");
            }
        }
    }
}
