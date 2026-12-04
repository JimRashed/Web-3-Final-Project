// Milestone 5: the AppHost composes the six services for local development. It is an orchestrator, not a
// runtime dependency — every service still starts on its own with `dotnet run`.
//
// Registrations use AddDotnetProject from Aspire.Hosting.Dotnet: the type-based AddProject<T> form is
// obsolete in Aspire 17 and the AppHost no longer needs a ProjectReference just to name a project.
var builder = DistributedApplication.CreateBuilder(args);

var identity = builder.AddDotnetProject("identity", "../QuizArena.Identity.Api/QuizArena.Identity.Api.csproj");
var statistics = builder.AddDotnetProject("statistics", "../QuizArena.Statistics.Api/QuizArena.Statistics.Api.csproj");
var questionBank = builder.AddDotnetProject("questionbank", "../QuizArena.QuestionBank.Api/QuizArena.QuestionBank.Api.csproj");
var lobby = builder.AddDotnetProject("lobby", "../QuizArena.Lobby.Api/QuizArena.Lobby.Api.csproj");
var gameplay = builder.AddDotnetProject("gameplay", "../QuizArena.Gameplay.Api/QuizArena.Gameplay.Api.csproj");
var notification = builder.AddDotnetProject("notification", "../QuizArena.Notification.Api/QuizArena.Notification.Api.csproj");

// Gameplay is the only service that calls the others (machine token): the references tell Aspire which
// endpoint configuration to inject, so the typed clients resolve https+http://<name> instead of a port.
gameplay
    .WithReference(questionBank)
    .WithReference(statistics)
    .WithReference(notification)
    .WithReference(lobby);

// The client is a Vite/React app rather than a .NET project, so it is not composed here yet; it keeps
// talking to the services over HTTP through its configured base addresses.
_ = identity;

builder.Build().Run();
