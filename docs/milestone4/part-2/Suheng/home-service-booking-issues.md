# Work-item drafts — Home Service Booking Platform

**Filed on 2026-11-30.** These were drafted from the [review record](home-service-booking-review.md) at
course revision `1ec5c23` on `milestone-4`, then searched against their tracker (58 existing items) before
filing. D1 was already tracked, so its evidence was added there; D2–D4 were created and linked under their
milestone item #39. **The owning team assigns the owner** — the reviewer assigned nobody.

| Draft | Outcome |
|---|---|
| D1 — private cache policy | evidence added to their existing [#59](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/59) |
| D2 — non-multipart upload status | created as [#63](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/63) |
| D3 — upload limit before binding | created as [#64](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/64) |
| D4 — agent guidance | created as [#65](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/65) |

Each draft is written to be pasted into a GitHub issue or an Azure DevOps work item with the field names
used by this milestone.

---

## D1 — Set a private cache policy on picture reads

**Severity:** P2
**Area:** profile picture
**Link to milestone:** Milestone 4 — Security and cross-device profiles

### Description

`GET /users/me/picture` returns the caller's private image bytes with no cache headers. The response is
`200` with the image body, so a browser or an intermediary can keep the private picture after the session
ends; the response also lacks `X-Content-Type-Options: nosniff`, so a mis-typed stored value could be
interpreted by content sniffing. The team's own threat model already recommends the fix and records the
decision as pending, which means the behaviour is currently shipped as accepted risk rather than closed.

### Evidence

- `src/User.Api/Controllers/UserController.cs:61` — `GetMyPicture` returns `File(...)`; no header is set on the response.
- `docs/threat-model-user-api.md:9` — residual risk: "`GET /users/me/picture` does not set an explicit cache policy. Recommend `Cache-Control: private, no-store` …".
- No test asserts response headers for this route.

### Acceptance criteria

- [ ] A successful picture read carries `Cache-Control: private, no-store` and `X-Content-Type-Options: nosniff`.
- [ ] A `404` from the same route carries both headers too.
- [ ] An automated test asserts both headers, so a refactor that removes them fails the suite.

---

## D2 — Define and test the status a non-multipart upload receives

**Severity:** P2
**Area:** tests
**Link to milestone:** Milestone 4 — Security and cross-device profiles

### Description

The upload route accepts only `multipart/form-data`. A request with another content type was observed as
`403` in the test host, the probe test was removed, and the contract documents the status as "cause not
investigated". A client that sends the wrong content type therefore has no documented answer, and no test
would catch a change in behaviour. The likely correct answer for an unsupported media type is `415`; if
`403` is intended, the reason has to be documented rather than left open.

### Evidence

- `src/User.Api/Controllers/UserController.cs:72` — `[Consumes("multipart/form-data")]`.
- `docs/user-api-contract.md:124` — "Non-multipart observation … observed 403 in the test host, cause not investigated."
- `docs/user-api-test-evidence.md:32` — probe expected `400`, observed `403`, and "is not present in the final suite".

### Acceptance criteria

- [ ] A `PUT` with a valid mapped Customer token and a non-multipart body returns the documented status (`415` expected).
- [ ] The contract states that status, or explains why `403` is correct.
- [ ] An automated test covers the result; the removed probe is restored.

---

## D3 — Enforce the documented upload limit before the body is buffered

**Severity:** P3
**Area:** profile picture
**Link to milestone:** Milestone 4 — Security and cross-device profiles

### Description

The documented maximum of 5 MiB is checked on the bound `IFormFile`, after the multipart body has been read
and buffered. No request-size or multipart-body limit is configured in the solution, so a body well above
the documented limit is accepted into memory or the temp directory before it is rejected, bounded only by
the host default. This is a resource-exhaustion surface rather than a correctness defect: the saved picture
is still correct.

### Evidence

- `src/User.Api/Controllers/UserController.cs:78` — `PutMyPicture([FromForm] IFormFile? file)`; the length check runs inside the action.
- No `RequestSizeLimit`, `MultipartBodyLengthLimit`, `FormOptions` or `MaxRequestBodySize` anywhere in the solution.
- `docs/threat-model-user-api.md` — "Real Kestrel request-body limits were not exercised."

### Acceptance criteria

- [ ] The documented 5 MiB limit is also enforced at the request layer, so an oversized body is refused without being buffered.
- [ ] A test proves a body well above the limit is rejected and leaves the saved picture unchanged.

---

## D4 — Correct the agent guidance that skips the authorization check

**Severity:** P2
**Area:** agent guidance
**Link to milestone:** Milestone 4 — Security and cross-device profiles

### Description

The `api-endpoints` skill tells the agent to "Check authorization behavior only where authorization is
actually implemented". The most important authorization finding is a protected operation with no policy at
all, and this line tells the agent to stay silent in exactly that case. No agent or skill in the
repository requires a protected operation to name a policy, so an agent following the guidance can pass a
review of an endpoint that reads user data anonymously.

### Evidence

- `.github/skills/api-endpoints/SKILL.md:41` — the instruction quoted above.
- `.github/agents/api-service.agent.md` — no rule that a protected operation declares a named policy.
- Current code does name a policy on every private route (`CustomerPrivateProfile`), so the guidance is the only place the gap exists.

### Acceptance criteria

- [ ] The skill requires every endpoint that reads or writes user data to declare a named authorization policy, and treats a missing policy as a finding.
- [ ] The agent documentation states the same rule.
- [ ] A review of a route added without a policy produces a finding rather than a pass.
