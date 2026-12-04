# Milestone 4 Part 2 — Home Service Booking Platform review

Suheng Li reviewed **Home Service Booking Platform** at commit `1ec5c23` on `milestone-4` (the current
integration branch; `feature/milestone-4-security` exists and is contained in it, so the integration
branch was reviewed rather than the component branch alone). Repository:
<https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_git/HomeServiceBookingPlatform>.

Access: the repository is private. It was read with a read-only Azure DevOps personal access token
scoped to `Code: Read`, cloned into a local directory and never written back. Nothing was pushed, no pull
request was opened, and no file in the reviewed repository was changed.

**Status: DRAFT — awaiting human confirmation before any work item is filed.**

## What was read first

`README.md`, `docs/security.md`, `docs/threat-model-user-api.md`, `docs/user-api-contract.md`,
`docs/user-api-test-evidence.md`, `docs/integration.md` and `docs/architecture.md`, then the code they
describe: `User.Api` controllers and policies, `User.Data` picture storage, the `ApiSecurity` shared
library, the MVC client's profile page, and the tests named as evidence.

## Checks executed

| Check | Command | Result |
|---|---|---|
| Reach the repository | Azure DevOps REST, `_apis/git/repositories` | 200, one repository `HomeServiceBookingPlatform` |
| Branch selection | `git merge-base --is-ancestor` | `feature/milestone-4-security` **is** contained in `milestone-4`, so the integration branch is the superset |
| Working tree | `git clone --branch … --single-branch` | succeeded, HEAD `1ec5c23` |
| Their documented build | `dotnet build HomeServiceBookingPlatform.slnx -m:1` | **not executed — environment** (`NU1301: Unable to load the service index for source https://api.nuget.org/v3/index.json`, `The SSL connection could not be established`, `No credentials are available in the security package`). PowerShell and `curl.exe` to the same host also fail in the review environment while node's TLS stack succeeds, so the failure is the reviewer's environment, not the project |
| Their documented tests | `dotnet test` | **not executed**, same restore failure |

Because the restore could not run, every claim below is grounded in the repository's own files and the
error output above, never in an assumed run. Their recorded results (813 passing) remain **their** claim:
this review did not reproduce them.

## Retained findings

### F1 — Set a private cache policy on picture reads

**P2 · Profile picture.** Their own item
[#59](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/59) already covers
this, so evidence was added there instead of filing a duplicate.

`GET /users/me/picture` returns the stored bytes with no cache headers. A private
image can therefore be kept by the browser or an intermediary after the session ends, and is served
without `X-Content-Type-Options: nosniff`.

Evidence

- `src/User.Api/Controllers/UserController.cs:61` — `GetMyPicture` returns `File(picture.Content, picture.ContentType)` and sets no header.
- `docs/threat-model-user-api.md:9` — their own residual risk: "`GET /users/me/picture` does not set an explicit cache policy. Recommend `Cache-Control: private, no-store` … pending the owner's decision, no production change is made."
- No test asserts response headers on the route.

Acceptance criteria

- [ ] A `200` from the picture route carries `Cache-Control: private, no-store` and `X-Content-Type-Options: nosniff`; a `404` carries them too.
- [ ] A test asserts both headers, so a future refactor cannot silently drop them.

### F2 — Define and test what a non-multipart upload receives

**Filed: [#63](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/63).**

**P2 · Tests.** The upload route accepts only `multipart/form-data`. A request with another content type
was observed as `403` in the test host, the probe test was then **deleted**, and the contract records the
status as "cause not investigated". A client that sends the wrong content type today has no documented
answer, and nothing in the suite would notice if the behaviour changed again.

Evidence

- `src/User.Api/Controllers/UserController.cs:72` — `[Consumes("multipart/form-data")]` on `PutMyPicture`.
- `docs/user-api-contract.md:124` — "Non-multipart observation … rejected before validation (observed 403 in the test host, cause not investigated)."
- `docs/user-api-test-evidence.md:32` — the probe `PutPicture_WithNonMultipartBody_ReturnsBadRequest` failed (expected 400, observed 403) and "is not present in the final suite".

Acceptance criteria

- [ ] A `PUT` with a valid mapped Customer token and a non-multipart body returns the documented status, and `415` is the expected answer for an unsupported media type.
- [ ] If `403` is intended, the contract says why and the reason is not "not investigated".
- [ ] An automated test covers the result; the probe is restored rather than dropped.

### F3 — Reject oversized uploads before the body is buffered

**Filed: [#64](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/64).**

**P3 · Profile picture.** The 5 MiB limit is checked on the bound `IFormFile`, i.e. after the multipart body
has been read and buffered. No request-size or multipart limit is configured anywhere in the solution, so
the effective ceiling is the host default rather than the documented 5 MiB, and a large body is accepted
into memory or the temp directory before it is rejected.

Evidence

- `src/User.Api/Controllers/UserController.cs:78` — `PutMyPicture([FromForm] IFormFile? file)`; the length check runs inside the action.
- `git grep "RequestSizeLimit|MultipartBodyLengthLimit|FormOptions|MaxRequestBodySize"` — **no match** in the solution.
- `docs/threat-model-user-api.md` residual risk: "Real Kestrel request-body limits were not exercised."

Acceptance criteria

- [ ] The documented 5 MiB limit is also enforced at the request layer, so an oversized body is refused without being buffered.
- [ ] A test proves a body well above the limit is rejected and leaves the saved picture unchanged.

### F4 — Stop telling the agent to skip the authorization check

**Filed: [#65](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/65).**

**P2 · Agent guidance.** The `api-endpoints` skill instructs the agent to "Check authorization behavior only
where authorization is actually implemented". That is inverted: the case that most needs reporting is a
route that reads or writes user data with **no** policy, and this line tells the agent to stay silent
there. Nothing else in `.github/agents/` or `.github/skills/` requires a protected endpoint to name a
policy.

Evidence

- `.github/skills/api-endpoints/SKILL.md:41` — "Check authorization behavior only where authorization is actually implemented."
- `.github/agents/api-service.agent.md` — lists testing and documentation steps but no rule that a protected operation must declare a named policy.
- The code itself is correct here (every private route names `CustomerPrivateProfile`), which is exactly why the guidance is the only place the gap can hide.

Acceptance criteria

- [ ] The skill requires every endpoint that reads or writes user data to declare a named authorization policy, and treats a missing policy as a finding.
- [ ] The agent documentation states the same rule, so a review cannot conclude "no authorization implemented, nothing to check".

## Considered and discarded

| Candidate | Why it was not filed |
|---|---|
| WebP uploads are unsupported | The contract deliberately lists PNG and JPEG only and the validator enforces that set; a supported-format choice is not a defect |
| `GET /users/{id}` returns `id` and `name` anonymously | An explicit, documented classroom directory decision; no private field, no picture reference |
| A 6 MiB upload returns `400` rather than `413` | Their published contract says `400` for oversize and the tests assert it; the status differs from common practice but is documented and consistent |
| `feature/milestone-4-security` has no picture feature | It is the identity-resolution component, not the integration branch; `milestone-4` contains it plus the picture work, so there was nothing missing to report |
| Tests use SQLite rather than SQL Server | Documented residual risk, and the production store is still EF Core over the shared database; no behavioural claim depends on SQLite-specific behaviour |
| Picture bytes are `varbinary(max)` with no database check constraint | No documented requirement and no observed failure; a hardening preference, not grounded in their own contract |

## Tracker outcome

Their Azure Boards were read with a token that has **Work Items: Read and write**, so this time the tracker
was searched before anything was filed. **58 existing work items** were listed.

- **[#59](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/59)** — "User.Api: add Cache-Control and nosniff headers to the picture response", state *To Do*. It already covers F1, so evidence (code line, their own threat-model line, the missing header assertion, suggested acceptance) was **added as a comment** instead of filing a duplicate.
- **[#63](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/63)** — created for F2, "define and test the status a non-multipart picture upload receives", P2, tagged *Milestone 4; review; tests*.
- **[#64](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/64)** — created for F3, "enforce the documented picture size limit before the body is buffered", P3, tagged *Milestone 4; review; profile picture*.
- **[#65](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/65)** — created for F4, "correct the api-endpoints skill that tells the agent to skip the authorization check", P2, tagged *Milestone 4; review; agent guidance*.

The three new items are linked as children of their milestone item
[#39](https://dev.azure.com/2468641/Home%20Service%20Booking%20Platform/_workitems/edit/39) ("Milestone 4 –
Security and Private Profile Pictures"). **No owner was assigned by the reviewer**; the owning team assigns
its own owner.

### Screenshots of the filed items

Captured from their Azure Boards on 2026-11-30, after filing, as proof that the items exist in their
tracker rather than only in this record.

| File | What it shows |
|---|---|
| [work-items-overview.png](evidence/work-items-overview.png) | the `Issues` list, newest first: #65, #64, #63, all `To Do`, unassigned, tagged `Milestone 4` |
| [work-item-63.png](evidence/work-item-63.png) | #63 in full: title, tags, state, area/iteration, description, evidence and acceptance criteria |
| [work-item-64.png](evidence/work-item-64.png) | #64 in full, the same layout |
| [work-item-65.png](evidence/work-item-65.png) | #65 in full, the same layout |

There is no screenshot for #59 because nothing new was created there: the evidence was added as a comment on
their existing item, which the link above opens.


## Guidance change in our repository

The same missing checks apply to us: our `.github/skills/code-review/SKILL.md` security section asked only
for input validation and "no hardcoded credentials". It now also requires a named policy per protected
operation, a private cache policy on private binary responses, upload limits enforced before binding, and
that a deleted security probe is itself a finding. That is the gap F1–F4 exposed, written generally — no
other team's route names, class names or product name were added.

## Human confirmation

**Confirmed by Suheng Li (reviewing team) on 2026-11-30**, who approved filing the findings. Four findings
were presented, all four were retained; the reviewer filed three new items and added evidence to one
existing item.
