# Milestone 5 demo script

Fifteen minutes per team: 8–10 minutes of slides, 5–7 minutes of demo, then questions. This script is the
demo half. It runs against the **deployed** stack, not `localhost`, and every member drives their own section.

Fill the placeholders marked `«…»` from `deployment.md` and the Azure inventory at rehearsal time — do not
paste a real hostname or resource id into this file by hand twice.

## Before the room fills (pre-flight, not on stage)

| Check | Command | Expected |
|---|---|---|
| Deployment healthy | `az containerapp list -g «resource-group» -o table` | every app `Running`, revision healthy |
| Client reachable | open the client HTTPS URL in a private window | sign-in page, not an error |
| APIs healthy | `curl https://«api-host»/health` for each exposed API | `200`, JSON status `ok` |
| Keycloak reachable | open `https://«keycloak-host»/realms/quizarena/.well-known/openid-configuration` | `200` JSON |
| Clean session | private window, no old cookies, no tester account signed in | anonymous page |
| Fallback recording | present on the **second** device, timestamped today | plays without network |
| Screen hygiene | no `.env`, no terminal with secrets, unrelated tabs closed | — |

## The run (5–7 minutes)

| # | Step | Who | What the room should see | Expected |
|---|---|---|---|---|
| 1 | Open the deployed client URL, sign in as `player-a` | «member A» | Keycloak login screen, then the arena home with the player name | signed in, name visible |
| 2 | Create a lobby and copy the join code | «member A» | lobby screen with the code | lobby created |
| 3 | In a second browser window, sign in as `player-b` and join with the code | «member B» | the guest sees the same lobby | both players listed |
| 4 | Start the match and answer one question from each side | «member A» then «member B» | questions, then scores | match completes, result recorded |
| 5 | Open the leaderboard | «member B» | the new result appears (Statistics) | entry present |
| 6 | Upload a profile picture from one window, then reload the other | «member A» | the same picture on the second device | picture visible, `private, no-store` |
| 7 | **Edge case:** attempt an upload over the documented limit, or call a protected route without a token | «member C» | the documented client error, saved picture unchanged | refused, state unchanged |
| 8 | Show `GET /health` on one deployed API, then the Azure resource list | «member C» | healthy JSON, then the container apps and registry | `200`, resources listed |
| 9 | Close on the architecture slide | «member D» | deployed diagram | — |

Each member narrates what happens on screen while they drive their own step. Nobody reads another
member's lines.

## Fallback

If the deployment is unreachable (network, quota, expired subscription):

1. Say so plainly: "the live stack is unavailable, this is the recorded fallback from «date»".
2. Play the recording from the second device.
3. Continue with the health and resource-list steps **if** the Azure portal still answers; otherwise show
   the recorded inventory and stop claiming anything is live.

## Questions we expect

- Why Aspire: one composition, service discovery instead of hard-coded ports, health and telemetry in one place.
- What the containers contain: one image per service, configuration injected at deploy time, no secrets baked in.
- Service boundaries: each service owns its schema; Gameplay calls the others with a machine token.
- What breaks at scale: the outbox, Keycloak session limits, and the single SQL Server instance.

## After the room empties

- Tear down with the procedure in `deployment.md`, unless the instructor asks to keep it.
- Revoke the demo accounts' sessions and delete any test records created on stage.

## Status

Draft. Rehearsal, the recorded fallback and the final URLs are recorded here once #196 is exercised on the
deployed stack; until then this script has not been run end to end.
