# Milestone 5 live demo script

The written version of the "Live demo script" slide (slide 10 of [`docs/presentation/milestone-5.pptx`](../../presentation/milestone-5.pptx)). It walks through the deployed QuizArena on Azure Container Apps: a health check, two players signing in, a shared lobby, a five-round match and the recorded result.

## Before you start

- **Deployed app:** https://client.politesky-66889eab.westus3.azurecontainerapps.io/
- **Browsers:** open one regular window and one private window, or two separate browser profiles, so the two players don't share a session.
- **Accounts:** `player-a` (host) and `player-b` (guest). Their passwords are kept privately by the team. Never type them where the audience can read them, and never put them on a slide or in the repository.
- **Fallback:** if the live site fails, play the [recorded demo](../deployment-evidence/fallback-recording.md) instead of this segment.

## Steps

### 1. Check the deployment

1. Open the deployed app.
2. Open https://client.politesky-66889eab.westus3.azurecontainerapps.io/services/identity/health.

**Expected:** the app loads, and the health endpoint returns HTTP 200.

The same check works for every API: `https://client.politesky-66889eab.westus3.azurecontainerapps.io/services/<service>/health`, where `<service>` is `identity`, `statistics`, `questionbank`, `lobby`, `gameplay` or `notification`. The APIs have internal ingress only, so the browser reaches them through the client's `/services/` proxy.

### 2. Sign in twice

1. In the first window, sign in as `player-a`.
2. In the second window, sign in as `player-b`.

**Expected:** each sign-in goes to Keycloak and returns to QuizArena signed in.

### 3. Create and join a lobby

1. As `player-a`, create a lobby and note its code.
2. As `player-b`, join the lobby with that code.

**Expected:** both players appear in the lobby's member list.

### 4. Start and play the match

1. As `player-a` (the host), lock the lobby and start the match.
2. As `player-b` (the guest), open **Notifications** and choose **Open match**.
3. Both players answer all five rounds.

**Expected:** both players move through the same five questions.

### 5. Verify the outcome

1. Check that both players see the same final result.
2. Open **Statistics** and show the same match in the match history.
3. As `player-b`, show the **View result** notification.

**Expected:** the results match, the match is saved in Statistics history, and the guest has a result notification.

## Extra checks if there's time

- **Keycloak realm discovery:** https://keycloak.politesky-66889eab.westus3.azurecontainerapps.io/realms/quizarena/.well-known/openid-configuration returns the realm's OIDC configuration.
- **Authorization:** an anonymous request to https://client.politesky-66889eab.westus3.azurecontainerapps.io/services/identity/api/users/me returns HTTP 401.

## Local backup

If Azure is unavailable but a laptop has the stack running, the same steps work against the local app at http://localhost:5173/ (see [`apphost.md`](../apphost.md) for how to start it).

## Never show on screen

- passwords, client secrets and tokens
- the Azure subscription id, including on Azure portal pages
- connection strings and Container App secret values
