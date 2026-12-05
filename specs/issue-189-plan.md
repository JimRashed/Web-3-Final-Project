# Issue #189 implementation plan

## Summary and architecture

[Issue #189](https://github.com/JimRashed/Web-3-Final-Project/issues/189) adds shared Aspire service defaults to the six standalone .NET 10 APIs. The dispatch request also includes local AppHost composition. GitHub tracks that composition separately in #190. Keep each service’s Domain, Data, API, and database ownership. Reuse the HTTP APIs for the React client and service-to-service calls.

## File inventory

- Create src/QuizArena.ServiceDefaults/QuizArena.ServiceDefaults.csproj and src/QuizArena.ServiceDefaults/Extensions.cs.
- Update src/QuizArena.{Identity,Statistics,QuestionBank,Lobby,Gameplay,Notification}.Api/{QuizArena.<Service>.Api.csproj,Program.cs}.
- Create src/QuizArena.AppHost/QuizArena.AppHost.csproj and src/QuizArena.AppHost/Program.cs. Add both new projects to QuizArena.sln.
- Update src/QuizArena.Gameplay.Api/Services/GameplayServiceOptions.cs and its corresponding existing startup configuration tests for the discovery URI scheme.
- Extend tests/QuizArena.{Identity,Statistics,QuestionBank,Lobby,Gameplay,Notification}.IntegrationTests/HealthEndpointTests.cs to check the two routes. Update tests/QuizArena.ArchitectureTests/ServiceBoundaryTests.cs to allow exactly the QuizArena.ServiceDefaults project from API projects only. Keep the existing own-layer reference requirements and reject similar or peer-service paths.
- Update README.md and .env.example for the local AppHost workflow and new configuration, if needed. Reuse infra/oidc/quizarena-realm.json and the existing demo-user provisioning script.

## Ordered steps

1. Add ServiceDefaults, referencing the ASP.NET Core shared framework, Microsoft service discovery, and OpenTelemetry packages. Register common telemetry and a tagged liveness check. Configure the default HttpClient pipeline for service discovery. Map anonymous /alive only. Reference the library and call its registration and endpoint extensions in all six APIs around builder.Build(). Preserve the /health route, payload, and authorization behavior.
2. Add a single net10.0 AppHost using Microsoft.NET.Sdk and the Aspire 17.0.1 AppHost and Dotnet hosting packages. Register all API project paths with AddDotnetProject. Configure SQL Server with a persistent volume and six independently named databases. Inject each connection under DefaultConnection, wait for the database, and wire startup migrations using the owning API’s DbContext only when AppHost opts in.
3. Compose Keycloak with its existing realm import, stable host HTTP port 8080, and persistent development data. Feed the same externally supplied Gameplay client secret to Keycloak and Gameplay. Register the React frontend and inject browser-visible Vite API and identity URLs. Preserve browser redirect and CORS compatibility, using port 5173 unless the existing settings are updated together.
4. Use WithReference for Gameplay dependencies, configure logical https+http service names, and accept that scheme in Gameplay’s URL validation. Retain explicitly configured HTTP/HTTPS URLs for standalone operation. Use health probes in the AppHost and advertise the frontend and browser-used APIs.
5. Document prerequisites, configuration and the local launch commands in README.md. Show how to verify dashboard health, provision demo users, and launch one API independently.

## Acceptance coverage

- Warning-free solution build includes both projects (steps 1–2).
- Six APIs preserve the existing /health response and add anonymous /alive (step 1).
- Existing suites retain behavior and enforce service boundaries (steps 1 and 4).
- AppHost starts APIs, independent SQL databases, Keycloak and the frontend, and wires discovery using stable resource references (steps 2–4).
- A dashboard check and standalone launch establish local composition and independent execution (step 5).

## Testing strategy

Add /alive cases to existing integration tests and retain their /health payload assertions. Cover the discovery URI alongside current Gameplay URL validation cases. Use the architecture tests to verify peer-service references stay forbidden. Validate a fresh Aspire SQL data volume with migrations and a restarted volume with persistent data when Docker is available.

## Validation commands

Run from the repository root.

1. dotnet restore QuizArena.sln
2. dotnet build QuizArena.sln --no-restore -warnaserror
3. dotnet format QuizArena.sln --verify-no-changes --no-restore
4. dotnet test QuizArena.sln --no-build --verbosity normal
5. With Aspire CLI and Docker, run aspire run from the solution root, confirm dashboard health, check the frontend and one dependent call, stop the AppHost, and run dotnet run --project src/QuizArena.Identity.Api/QuizArena.Identity.Api.csproj with the documented standalone configuration. Verify /health and /alive on the standalone endpoint.

## Risks and out of scope

Aspire CLI and Docker are unavailable on this host. Runtime verification of container resources, fresh migrations, end-to-end discovery, and dashboard health requires those tools. Record what actually ran. Azure publishing, changes to application features, and GitHub changes to #190 are outside this run.
