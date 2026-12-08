using Aspire.Hosting.Dotnet;
using QuizArena.AppHost;

var builder = DistributedApplication.CreateBuilder(args);

if (builder.ExecutionContext.IsPublishMode)
{
    AzureDeployment.Configure(builder);
    builder.Build().Run();
    return;
}

var keycloakAdminPassword = builder.AddParameter("keycloak-admin-password", secret: true);
var gameplayClientSecret = builder.AddParameter("gameplay-client-secret", secret: true);
var keycloak = builder.AddContainer("keycloak", "quay.io/keycloak/keycloak", "26.7.5")
    .WithArgs("start-dev", "--import-realm")
    .WithEnvironment("KC_BOOTSTRAP_ADMIN_USERNAME", builder.Configuration["KC_BOOTSTRAP_ADMIN_USERNAME"] ?? "admin")
    .WithEnvironment("KC_BOOTSTRAP_ADMIN_PASSWORD", keycloakAdminPassword)
    .WithEnvironment("QUIZARENA_GAMEPLAY_CLIENT_SECRET", gameplayClientSecret)
    .WithEnvironment("KC_HOSTNAME", "http://localhost:8080")
    .WithEnvironment("KC_HEALTH_ENABLED", "true")
    .WithBindMount("../../infra/oidc", "/opt/keycloak/data/import", isReadOnly: true)
    .WithVolume("quizarena-aspire-keycloak", "/opt/keycloak/data")
    .WithHttpEndpoint(port: 8080, targetPort: 8080, name: "http")
    .WithHttpHealthCheck("/realms/quizarena/.well-known/openid-configuration");

var sql = builder.AddSqlServer("sql").WithDataVolume("quizarena-aspire-sql");
var identity = AddApi("identity", "Identity");
var statistics = AddApi("statistics", "Statistics");
var questionBank = AddApi("questionbank", "QuestionBank");
var lobby = AddApi("lobby", "Lobby");
var notification = AddApi("notification", "Notification");
var gameplay = AddApi("gameplay", "Gameplay")
    .WithReference(lobby)
    .WithReference(questionBank)
    .WithReference(statistics)
    .WithReference(notification)
    .WaitFor(lobby)
    .WaitFor(questionBank)
    .WaitFor(statistics)
    .WaitFor(notification)
    .WithEnvironment("ServiceUrls__Lobby", "https+http://lobby")
    .WithEnvironment("ServiceUrls__QuestionBank", "https+http://questionbank")
    .WithEnvironment("ServiceUrls__Statistics", "https+http://statistics")
    .WithEnvironment("ServiceUrls__Notification", "https+http://notification")
    .WithEnvironment("Authentication__MachineClientSecret", gameplayClientSecret);

var client = builder.AddViteApp("client", "../QuizArena.Client")
    .WithEndpoint("http", endpoint =>
    {
        endpoint.Port = 5173;
        endpoint.TargetPort = 5173;
        endpoint.IsProxied = false;
    })
    .WithExternalHttpEndpoints()
    .WithHttpHealthCheck("/")
    .WithReference(keycloak.GetEndpoint("http"))
    .WaitFor(keycloak)
    .WithEnvironment("VITE_OIDC_URL", "http://localhost:8080");

foreach (var api in new[] { identity, statistics, questionBank, lobby, gameplay, notification })
{
    client.WithReference(api)
        .WaitFor(api)
        .WithEnvironment($"VITE_{api.Resource.Name.ToUpperInvariant()}_API_URL", api.GetEndpoint("http"));
}

builder.Build().Run();

IResourceBuilder<DotnetProjectResource> AddApi(string name, string service)
{
    var database = sql.AddDatabase($"{name}-db", $"QuizArena{service}Db");
    return builder.AddDotnetProject(name, $"../QuizArena.{service}.Api/QuizArena.{service}.Api.csproj")
        .WithReference(database, connectionName: "DefaultConnection")
        .WaitFor(database)
        .WaitFor(keycloak)
        .WithEnvironment("Database__MigrateOnStartup", "true")
        .WithHttpHealthCheck("/alive")
        .WithExternalHttpEndpoints();
}
