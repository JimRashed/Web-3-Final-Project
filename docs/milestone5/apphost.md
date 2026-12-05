# Running QuizArena with the Aspire AppHost

This guide covers issue #191. `src/QuizArena.AppHost` starts the whole local stack with one command: SQL Server, Keycloak, the six APIs and the React client. The six APIs still run without it, as the [standalone proof](#standalone-proof) below shows.

The AppHost is for local development only. Azure deployment is covered by #192 and #193.

## Resources

| Aspire resource | What it is | Address on your machine |
|---|---|---|
| `sql` | SQL Server container, data in the `quizarena-aspire-sql` volume | Assigned by Aspire (see the dashboard) |
| `identity-db`, `statistics-db`, `questionbank-db`, `lobby-db`, `gameplay-db`, `notification-db` | One database per service (`QuizArena<Service>Db`) on `sql` | n/a |
| `keycloak` | Keycloak 26.7.5 with the `quizarena` realm imported from `infra/oidc`, data in the `quizarena-aspire-keycloak` volume | http://localhost:8080 |
| `identity` | Identity API | http://localhost:5101 |
| `statistics` | Statistics API | http://localhost:5102 |
| `questionbank` | QuestionBank API | http://localhost:5103 |
| `lobby` | Lobby API | http://localhost:5104 |
| `gameplay` | Gameplay API; reaches the other four APIs through service discovery (`https+http://lobby` and so on) | http://localhost:5105 |
| `notification` | Notification API | http://localhost:5106 |
| `client` | React client (Vite) | http://localhost:5173 |

Each API gets its own database as `ConnectionStrings:DefaultConnection` and applies only its own migrations at startup (`Database:MigrateOnStartup`, honoured in Development only). No API can see another service's database.

The API ports are the ones in each API's launch profile. Aspire's proxy listens on them and forwards to a port it assigns to the process. As a result, the client, CORS settings and `tests/e2e` scripts work unchanged.

## Before the first run

You need:

- the .NET 10 SDK
- Docker Desktop, running
- Node 22.12 or later
- optionally, the Aspire 17 CLI, for `aspire run`

Ports 8080, 5173 and 5101–5106 must be free. Stop the non-Aspire stack first with `./scripts/stop-milestone3.ps1`, then `docker stop quizarena-keycloak-1`.

1. Copy `.env.example` to `.env` and fill in the blank values, if you have not done so already.
2. Give the AppHost the two secrets it needs. Use the **same values** as in `.env`. They go into your user-secrets store, never into the repository.

   ```powershell
   dotnet user-secrets set "Parameters:keycloak-admin-password" "<KC_BOOTSTRAP_ADMIN_PASSWORD from .env>" --project src/QuizArena.AppHost
   dotnet user-secrets set "Parameters:gameplay-client-secret" "<QUIZARENA_GAMEPLAY_CLIENT_SECRET from .env>" --project src/QuizArena.AppHost
   dotnet user-secrets list --project src/QuizArena.AppHost   # check that both keys are listed
   ```

   The Keycloak admin user is `admin`. If your `.env` uses another `KC_BOOTSTRAP_ADMIN_USERNAME`, set that variable in the shell before starting the AppHost.

## Run the stack

From the repository root, use either command:

```powershell
aspire run --apphost src/QuizArena.AppHost/QuizArena.AppHost.csproj
# or, without the Aspire CLI:
dotnet run --project src/QuizArena.AppHost
```

The console prints a dashboard link (`https://localhost:17220/login?t=...`). Open it and wait until every resource shows **Running** and healthy. Keycloak takes the longest on its first import.

On a fresh Keycloak volume, create the two demo players from a second terminal:

```powershell
node --env-file=.env infra/oidc/provision-demo-users.mjs
```

Then open http://localhost:5173 and sign in as `player-a` or `player-b`. The password is `QUIZARENA_DEMO_PASSWORD` from `.env`.

### What a healthy run looks like

On 5 December 2026 on Windows 11, with Docker Desktop and fresh volumes:

| Check | Result |
|---|---|
| Keycloak discovery document, `http://localhost:8080/realms/quizarena/.well-known/openid-configuration` | 200 |
| React client, `http://localhost:5173/` | 200 |
| `/health` on all six APIs (5101–5106) | 200, `{"status":"ok"}` |
| `/alive` on all six APIs (5101–5106) | 200, `Healthy` |
| `node tests/e2e/api-journey.mjs` (sign-in, lobby, five rounds, outbox to Statistics and Notification, ownership check) | 10/10 passed |

## Standalone proof

Every API still starts on its own with `dotnet run`, using its launch profile and with no AppHost involved. Stop the AppHost first, then run:

```powershell
dotnet run --project src/QuizArena.Identity.Api
```

In a second terminal:

```powershell
curl.exe -i http://localhost:5101/health
curl.exe -i http://localhost:5101/alive
```

Recorded output (5 December 2026, AppHost stopped):

```text
HTTP/1.1 200 OK
Content-Type: application/json; charset=utf-8
Server: Kestrel

{"status":"ok"}

HTTP/1.1 200 OK
Content-Type: text/plain
Server: Kestrel
Cache-Control: no-store, no-cache

Healthy
```

`/health` and `/alive` need no database or token. Signing in and other database-backed features need SQL Server and Keycloak. For those, use `./scripts/start-milestone3.ps1` (see the README section "Run locally without Aspire").

## Where the data lives

The AppHost keeps its data in two named Docker volumes, separate from the non-Aspire stack's `quizarena_keycloak-data` volume and LocalDB databases:

| Volume | Contents |
|---|---|
| `quizarena-aspire-sql` | The six service databases |
| `quizarena-aspire-keycloak` | The Keycloak realm, demo players and sessions |

Both volumes survive restarts. Keycloak imports the realm, including the Gameplay client secret, only the first time. If you change a secret later, remove the Keycloak volume (see below) so that the realm is imported again.

## Stop and clean up

- **Stop:** press `Ctrl+C` in the AppHost terminal. This stops the APIs and client and removes the SQL Server and Keycloak containers; the volumes stay.
- **If the AppHost was killed instead** (terminal closed, process ended): the containers can keep running and block the next start. Remove them by hand:

  ```powershell
  docker ps --format "{{.Names}}"          # look for sql-<suffix> and keycloak-<suffix>
  docker rm -f <sql-container> <keycloak-container>
  ```

- **Start again from empty data** (this deletes every match, statistic and player in the AppHost stack):

  ```powershell
  docker volume rm quizarena-aspire-sql quizarena-aspire-keycloak
  ```

  Then run the stack again and re-provision the demo players.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Startup fails asking for `keycloak-admin-password` or `gameplay-client-secret` | The user secrets are missing. Repeat [Before the first run](#before-the-first-run), step 2. |
| `client` or `keycloak` fails with "address already in use" | The non-Aspire stack, or containers from a killed run, still hold 5173 or 8080. Stop them as described above. |
| Sign-in works but starting a match returns 503 | The Gameplay secret in user secrets differs from the one in the Keycloak volume. Make them match, or remove `quizarena-aspire-keycloak` and start again. |
| Keycloak stays unhealthy on first start | The realm import from the `infra/oidc` bind mount can be slow on Windows. Wait, or restart the `keycloak` resource from the dashboard. |
