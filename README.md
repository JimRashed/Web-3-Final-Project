# QuizArena

A two-player quiz game built as six independently runnable, layered ASP.NET Core (.NET 10) services with a React client and Keycloak sign-in.

**Milestone 3 report:** [docs/milestone3/architecture-and-reflection.md](docs/milestone3/architecture-and-reflection.md)

## Layout

| Path | Contents |
|---|---|
| `src/QuizArena.<Service>.{Domain,Data,Api}` | Identity, Statistics, QuestionBank, Lobby, Gameplay, Notification. Each has its own database and no references to other services. |
| `src/QuizArena.Client` | React 19 + TypeScript + Vite client (OIDC authorization code + PKCE) |
| `contracts/openapi/` | OpenAPI contract per service |
| `infra/` | Local Keycloak (Docker Compose) and the realm import |
| `tests/` | Unit, integration, security and architecture tests per service |
| `specs/` | Per-issue plans |
| `scripts/` | Start/stop scripts, the legacy data cutover tool and the traceability generator |
| `tests/e2e` | Live two-player journeys (browser, API, delivery retry) |

## Run locally with Aspire

Install the .NET 10 SDK, Aspire 17 CLI, Docker, and Node 22.12+. Trust the local development certificate with `dotnet dev-certs https --trust`. Stop any existing QuizArena development stack first so ports 5173 and 8080 are available.

Copy `.env.example` to `.env` and fill in the local values. Set these Aspire AppHost user secrets to the same values as the matching variables in `.env`:

| AppHost secret | Value from `.env` |
|---|---|
| `Parameters:keycloak-admin-password` | `KC_BOOTSTRAP_ADMIN_PASSWORD` |
| `Parameters:gameplay-client-secret` | `QUIZARENA_GAMEPLAY_CLIENT_SECRET` |

From the repository root, use `dotnet user-secrets set <key> <value> --project src/QuizArena.AppHost` for each secret. The Keycloak user defaults to `admin`; set `KC_BOOTSTRAP_ADMIN_USERNAME` in the parent shell if the `.env` uses another value. Keycloak applies these settings on first import; a persistent realm retains its existing credentials.

```powershell
aspire run --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj
```

In the Aspire dashboard, check that SQL Server, its six databases, Keycloak, the six APIs, and the React client start. Each API migrates only its own database in this local workflow. Open the client at http://localhost:5173. Once Keycloak is healthy, provision the demo players from a second terminal:

```powershell
node --env-file=.env infra/oidc/provision-demo-users.mjs
```

The AppHost creates persistent local SQL Server and Keycloak data volumes. It uses Aspire service discovery for Gameplay's downstream API calls, and retains `/health` alongside the shared `/alive` liveness endpoints.

To check standalone execution, stop the AppHost and run `dotnet run --project src/QuizArena.Identity.Api`. Check http://localhost:5101/health and http://localhost:5101/alive. Use the standalone setup below for database-backed features.

The full guide is in [docs/milestone5/apphost.md](docs/milestone5/apphost.md). It covers the resource list, data volumes, stopping and cleanup, troubleshooting, and the recorded standalone proof.

## Run locally without Aspire

Prerequisites: .NET 10 SDK, SQL Server LocalDB (or set `QUIZARENA_TEST_SQLSERVER`), Docker Desktop, and Node 22+.

```powershell
Copy-Item .env.example .env          # fill in the blank values; .env is git-ignored
docker compose --env-file .env -f infra/compose.yaml up -d
node --env-file=.env infra/oidc/provision-demo-users.mjs
dotnet build QuizArena.sln
dotnet test QuizArena.sln
cd src/QuizArena.Client; npm ci; npm run dev
```

Each API runs with `dotnet run --project src/QuizArena.<Service>.Api` on ports 5101–5106. Database and sign-in details are in [database operations](docs/milestone3/database-operations.md), [authentication](docs/milestone3/authentication.md) and [frontend setup](docs/milestone3/frontend-setup.md).

## Documentation

- Milestone 3: [report](docs/milestone3/architecture-and-reflection.md), [architecture decisions](docs/milestone3/architecture-decisions.md), [API contracts](docs/milestone3/api-contracts.md), [authorization matrix](docs/milestone3/authorization-matrix.md), [work allocation](docs/milestone3/work-allocation.md), [validation results](docs/milestone3/validation-results.md)
- Milestone 2 (historical): [architecture notes](docs/architecture-notes.md), [API contracts](docs/api-service-contracts.md), [database schema](docs/database-schema.md), [reflection](docs/reflection.md)
