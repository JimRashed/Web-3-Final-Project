# Milestone 4 Part 2 — CtrlEat review

Jimmy reviewed CtrlEat for QuizArena at commit `35400d9442ba364f72f19a9456eadd6806f29e79` on `feature/milestone-4-security`. The source review used the local copy of that commit. The live branch tip has yet to be verified. [CtrlEat repository](https://github.com/sarah-xq/ctrl-eat)

Jimmy confirmed six findings. The highest-impact one is a replacement failure that can leave an account without its saved picture. Jimmy excluded C6 after identifying the checked-in image as a demo asset.

## Tracker outcome

CtrlEat’s tracker showed zero open issues and 13 closed issues. The closed list included the original Milestone 4 implementation items. No open issue was available to update. The issue form displayed “No milestone” and offered no visible milestone assignment control. Automatic approval review rejected publication with that field unset. All six work items remain as drafts for the owning team. [CtrlEat issues](https://github.com/sarah-xq/ctrl-eat/issues) · [Work-item drafts](ctrl-eat-issues.md)

## Retained findings

### C1 — Preserve the current image when replacement fails

**P1 · Profile picture.** The storage adapter uses a stable account-and-format filename and opens it with `FileMode.Create`. A same-format replacement overwrites the existing object before the profile save. If the database save fails, cleanup deletes that object, leaving the previous database reference pointing to a missing file. The current failure test starts without an existing picture and throws before writing.

Evidence

- [`src/User.Data/LocalProfilePictureStorage.cs:36`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Data/LocalProfilePictureStorage.cs#L36)
- [`src/User.Api/Services/UserProfilePictureService.cs:55`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Services/UserProfilePictureService.cs#L55)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:220`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L220)
- [`Docs/Issue-26-profile-picture-api.md:33`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-26-profile-picture-api.md#L33)

Acceptance check. After a forced database-save failure during a same-format replacement, the previous image and metadata remain readable. A successful replacement returns the new image.

### C2 — Reject malformed images that pass signature checks

**P2 · Profile picture.** The domain rule checks marker bytes without parsing the image. Unit coverage treats a WebP header with no image payload as valid, and integration coverage accepts and serves back a marker-only JPEG fixture. The threat model requires malformed content to be rejected without changing the profile.

Evidence

- [`src/User.Domain/Entities/ProfilePicture.cs:105`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Domain/Entities/ProfilePicture.cs#L105)
- [`tests/User.UnitTests/ProfilePictureTests.cs:48`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.UnitTests/ProfilePictureTests.cs#L48)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:140`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L140)
- [`Docs/Milestone-4-threat-model.md:75`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Milestone-4-threat-model.md#L75)

Acceptance check. Valid JPEG, PNG, and WebP fixtures succeed. Malformed fixtures with matching signatures receive a client error and leave the prior image intact.

### C3 — Honor the 5 MiB encoded file limit

**P2 · Profile picture.** The contract allows a 5 MiB encoded file. The controller caps the entire request at 5 MiB, so multipart framing puts a file at the documented limit over the request cap. The current test checks rejection above the limit without checking acceptance at the limit.

Evidence

- [`src/User.Api/Controllers/UsersController.cs:45`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L45)
- [`Docs/Issue-25-profile-picture-contract.md:5`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-25-profile-picture-contract.md#L5)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:197`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L197)

Acceptance check. A valid multipart image at exactly 5 MiB succeeds, and an oversized image receives a client error without changing the saved picture.

### C4 — Test authentication and scope enforcement on picture routes

**P2 · Tests.** The picture actions declare read and write policies. Existing negative authentication and scope assertions target the profile and calorie-goal routes. Picture tests use tokens with both scopes, so they would miss policy removal or reversal on the picture routes.

Evidence

- [`src/User.Api/Controllers/UsersController.cs:45`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L45)
- [`src/User.Api/Controllers/UsersController.cs:89`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L89)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:81`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L81)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:139`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L139)

Acceptance check. Both picture endpoints return 401 without credentials and 403 with a valid token lacking the required scope. Each succeeds with its designated scope under the documented conditions.

### C5 — Test write isolation with distinct images

**P2 · Tests.** The cross-device test uses identical bytes for uploads from two different accounts. The first account's readback could still match if the second upload overwrote its picture, so the test does not establish write isolation.

Evidence

- [`tests/User.IntegrationTests/UserProfileApiTests.cs:243`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L243)
- [`Docs/Issue-28-cross-device-profile-picture.md:9`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-28-cross-device-profile-picture.md#L9)

Acceptance check. Upload distinct valid images as two different accounts, then verify that each account reads back its own image. Verify that an independent session for the first account also sees its original image.

### C7 — Add profile-image checks to validator guidance

**P3 · Agent guidance.** The validator delegates to a skill that explicitly lists token, scope, and secret checks. The skill leaves image parsing, private read/write isolation, and preservation after a failed replacement to general test review. C1, C2, and C5 show where those explicit checks would apply.

Evidence

- [`.github/agents/ctrl-eat-validator.agent.md:7`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/.github/agents/ctrl-eat-validator.agent.md#L7)
- [`.github/skills/ctrl-eat-validate/SKILL.md:7`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/.github/skills/ctrl-eat-validate/SKILL.md#L7)
- [`Docs/Milestone-4-threat-model.md:65`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Milestone-4-threat-model.md#L65)

Acceptance check. The validator checklist calls for evidence of malformed-image rejection, account isolation, and preservation of the previous picture when replacement fails.

## Excluded finding

**C6 — Committed profile image.** The QuizArena requester identified the checked-in JPEG as a CtrlEat demo asset. The review therefore excludes the candidate that runtime profile-image data had been committed. [Commit containing the demo asset](https://github.com/sarah-xq/ctrl-eat/commit/35400d9442ba364f72f19a9456eadd6806f29e79)

## QuizArena guidance assessment

QuizArena added three checks to its existing Validate skill. They cover how to validate these changes, so the Code Review agent’s read-only role already fits the work. [Validate skill](../../../../.github/skills/validate/SKILL.md) · [Code Review agent](../../../../.github/agents/code-review.agent.md)

- **C1** — For writes spanning multiple stores, verify that failure after the first write preserves the previous data and reference.
- **C2 and C3** — For uploads, verify content using valid and malformed fixtures and check the inclusive size limit through the HTTP endpoint.
- **C4 and C5** — Verify authentication and least-privilege behavior per protected operation. Use distinct account data and verify readback after a second account writes.
- **C7** — These checks address the corresponding gap in QuizArena’s validation checklist.

The [Validate skill diff](validate-skill.diff) records the changes on the Part 2 review branch.

## Validation evidence

- The User Domain project built with .NET 10.
- Solution build and test attempts hit `NU1301` because the environment could not resolve NuGet. API startup with `--no-restore` hit `NETSDK1004` because restore assets were missing. The targeted unit test assembly was discovered, but the run was stopped before a result.
- Docker was unavailable. `npm ci` failed, and subsequent client build and startup attempts reported missing dependencies. Browser sign-in, sign-out, and cross-device behavior remain unverified.

## Submission status

- The source review followed QuizArena’s read-only Code Review procedure. A separate run of the named agent remains pending.
- Verify the live CtrlEat branch tip and confirm the one-reviewer-per-team assignment.
- Ask CtrlEat to file the six drafts under Milestone 4 if milestone assignment remains unavailable. Add the issue links here when available.
- Open the Azure DevOps PR from `feature/milestone-4-part-2-review` into QuizArena’s usual integration branch. Include the milestone title, CtrlEat as the reviewed team, issue links or drafts, and the Validate skill diff. The configured `origin` is GitHub, so the Azure DevOps destination still needs to be verified.
- Keep the review branch after merge and submit the Azure DevOps PR URL on Lea.
