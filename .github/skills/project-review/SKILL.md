---
name: project-review
description: Review another team's repository read-only against the security, layering and testing requirements, confirm each finding in code or tests, and draft work items plus our own skill or agent updates.
---

# Project Review Protocol

Use this when asked to review someone else's project and to turn confirmed findings into work items.

## 1. Fix the target before reading anything

Record, in the review record:

- repository URL, the branch reviewed, and the **commit sha** the review applies to;
- whether the repository is reachable at all (public, or credentials supplied) and what the access method was.

A review without a commit is not reproducible and does not count.

## 2. Read the documents first, the code second

In this order: startup instructions → architecture notes → threat model → the milestone's evidence
(validation results, security decisions) → then code and tests.

The documents are what you hold the code against. A claim in the threat model with no test and no code
behind it is a finding; code that is merely organised differently is not.

## 3. Try their startup path, read-only

Follow their documented startup commands exactly. If it does not build or run, record the command, the
exit code and the first meaningful error line. **Do not fix their project to make it run** — a broken
startup is the finding.

If credentials, containers or licences are missing in this environment, say so and record the check as
not executed rather than as passed.

## 4. Inspect against the required areas

For each area, look for the failure mode, not for style:

| Area | The failure is |
|---|---|
| Authentication | a token accepted without signature/issuer/audience/expiry validation, or identity taken from a request field |
| Authorization | a protected operation with no policy, or an id taken from the client to reach another user's data |
| Secrets | a password, signing key or connection string in the repository, or local settings used as production secrets |
| Profile picture | no format or size check, the picture not following the account across devices, another user able to read or replace it, or a token in the image URL or a log |
| Layering | EF Core or ASP.NET Core referenced from Domain, business logic in a controller, the client talking to a database |
| Tests | a security claim with no automated check for its success **and** its documented failure case |
| Agent guidance | an instruction that contradicts the code, skips a security check, or lets an agent edit outside its layer |

## 5. Confirm, then discard

Every candidate finding must be grounded in **a file and symbol, a command and its result, or a
response and its status**. Anything the agent cannot ground is discarded, and the review record lists
what was discarded and why — that list is part of the evidence that the review was real.

## 6. Filing

Search their existing work items first; add evidence to an open one instead of filing a duplicate.

If we have permission to write to their tracker, create one item per confirmed finding. Otherwise put
the finished drafts in the review record and ask the owning team to file them. Never assign one of
their members; the owning team assigns the owner.

Each item needs: an action title, a description of what was observed and the impact, evidence with the
path and symbol or the command and result, acceptance criteria including the failure case, a severity
(`P0` blocking security or data loss, `P1` high-impact correctness or security, `P2` normal defect or
important missing test, `P3` low-risk improvement) and an area.

Do not file `P3` naming or formatting preferences. A different folder layout or framework choice is not
a finding.

## 7. Compare with our own guidance

For each confirmed finding ask: could one of **our** skills or agents have prevented this?

- a missing **procedure** (for example "exercise the authorization failure cases before finishing a
  security change") → update a skill;
- a missing **role constraint** (for example "map every protected endpoint to a named policy") → update
  an agent.

One focused change per gap, written generally: no other team's class names, routes or product names.
If no update is warranted, say so and name the finding that was considered.

## 8. The record

The review record contains: the target (URL, branch, commit), the access method, what was executed and
what was not, the confirmed findings with links to the items, the discarded candidates with reasons,
the skill or agent diff (or why there is none), and **who on our team confirmed the findings before
they were filed**. Agents draft; a human decides.
