# CtrlEat Milestone 4 issue drafts

Jimmy confirmed these findings for QuizArena. The tracker showed zero open issues when checked. The drafts are ready for CtrlEat to file under [Milestone 4: Security](https://github.com/sarah-xq/ctrl-eat/milestones/Milestone%204%3A%20Security) and assign to its own team members.

## C1 — Preserve the current image when replacement fails

- **Severity** P1
- **Area** Profile picture
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The storage adapter uses a stable account-and-format filename and opens it with `FileMode.Create`. A same-format replacement overwrites the existing object before the profile save. If the database save fails, cleanup deletes that object, leaving the previous database reference pointing to a missing file. The current failure test starts without an existing picture and throws before writing.

### Evidence

- [`src/User.Data/LocalProfilePictureStorage.cs:36`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Data/LocalProfilePictureStorage.cs#L36)
- [`src/User.Api/Services/UserProfilePictureService.cs:55`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Services/UserProfilePictureService.cs#L55)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:220`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L220)
- [`Docs/Issue-26-profile-picture-api.md:33`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-26-profile-picture-api.md#L33)

### Acceptance criteria

- [ ] After a forced database-save failure during a same-format replacement, the previous image and metadata remain readable.
- [ ] A successful replacement returns the new image.
- [ ] Automated coverage forces a database save failure after the new object is written and verifies both the prior bytes and metadata.

## C2 — Reject malformed images that pass signature checks

- **Severity** P2
- **Area** Profile picture
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The domain rule checks marker bytes without parsing the image. Unit coverage treats a WebP header with no image payload as valid, and integration coverage accepts and serves back a marker-only JPEG fixture. The threat model requires malformed content to be rejected without changing the profile.

### Evidence

- [`src/User.Domain/Entities/ProfilePicture.cs:105`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Domain/Entities/ProfilePicture.cs#L105)
- [`tests/User.UnitTests/ProfilePictureTests.cs:48`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.UnitTests/ProfilePictureTests.cs#L48)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:140`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L140)
- [`Docs/Milestone-4-threat-model.md:75`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Milestone-4-threat-model.md#L75)

### Acceptance criteria

- [ ] Valid JPEG, PNG, and WebP fixtures succeed.
- [ ] Malformed fixtures with matching signatures receive a client error and leave the prior image intact.
- [ ] Automated coverage uses valid and malformed fixtures for all three allowed formats.

## C3 — Honor the 5 MiB encoded file limit

- **Severity** P2
- **Area** Profile picture
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The contract allows a 5 MiB encoded file. The controller caps the entire request at 5 MiB, so multipart framing puts a file at the documented limit over the request cap. The current test checks rejection above the limit without checking acceptance at the limit.

### Evidence

- [`src/User.Api/Controllers/UsersController.cs:45`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L45)
- [`Docs/Issue-25-profile-picture-contract.md:5`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-25-profile-picture-contract.md#L5)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:197`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L197)

### Acceptance criteria

- [ ] A valid multipart image at exactly 5 MiB succeeds, and an oversized image receives a client error without changing the saved picture.
- [ ] An automated multipart HTTP test covers an image at the limit and one byte over it.

## C4 — Test authentication and scope enforcement on picture routes

- **Severity** P2
- **Area** Tests
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The picture actions declare read and write policies. Existing negative authentication and scope assertions target the profile and calorie-goal routes. Picture tests use tokens with both scopes, so they would miss policy removal or reversal on the picture routes.

### Evidence

- [`src/User.Api/Controllers/UsersController.cs:45`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L45)
- [`src/User.Api/Controllers/UsersController.cs:89`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/src/User.Api/Controllers/UsersController.cs#L89)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:81`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L81)
- [`tests/User.IntegrationTests/UserProfileApiTests.cs:139`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L139)

### Acceptance criteria

- [ ] Both picture endpoints return 401 without credentials and 403 with a valid token lacking the required scope.
- [ ] Each succeeds with its designated scope under the documented conditions.
- [ ] Automated HTTP tests exercise 401, 403, and success for each picture operation.

## C5 — Test write isolation with distinct images

- **Severity** P2
- **Area** Tests
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The cross-device test uses identical bytes for uploads from two different accounts. The first account's readback could still match if the second upload overwrote its picture, so the test does not establish write isolation.

### Evidence

- [`tests/User.IntegrationTests/UserProfileApiTests.cs:243`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/tests/User.IntegrationTests/UserProfileApiTests.cs#L243)
- [`Docs/Issue-28-cross-device-profile-picture.md:9`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Issue-28-cross-device-profile-picture.md#L9)

### Acceptance criteria

- [ ] Upload distinct valid images as two different accounts, then verify that each account reads back its own image.
- [ ] Verify that an independent session for the first account also sees its original image.
- [ ] An account with no image receives the documented 404 for its own image.

## C7 — Add profile-image checks to validator guidance

- **Severity** P3
- **Area** Agent guidance
- **Milestone** 4
- **Reviewing team** QuizArena

### Description

The validator delegates to a skill that explicitly lists token, scope, and secret checks. The skill leaves image parsing, private read/write isolation, and preservation after a failed replacement to general test review. C1, C2, and C5 show where those explicit checks would apply.

### Evidence

- [`.github/agents/ctrl-eat-validator.agent.md:7`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/.github/agents/ctrl-eat-validator.agent.md#L7)
- [`.github/skills/ctrl-eat-validate/SKILL.md:7`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/.github/skills/ctrl-eat-validate/SKILL.md#L7)
- [`Docs/Milestone-4-threat-model.md:65`](https://github.com/sarah-xq/ctrl-eat/blob/35400d9442ba364f72f19a9456eadd6806f29e79/Docs/Milestone-4-threat-model.md#L65)

### Acceptance criteria

- [ ] The validator checklist calls for evidence of malformed-image rejection, account isolation, and preservation of the previous picture when replacement fails.
- [ ] The validator reports missing evidence for these checks in its validation result.
