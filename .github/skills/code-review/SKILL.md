---
name: code-review
description: Review pull request diffs and staged code changes against security, testing coverage, architectural consistency, and error handling. Produces a structured audit log.
---

# Code Review Protocol

When requested to review a diff, branch, or pull request, conduct a structured evaluation and produce the required findings deliverable.

## 1. Review Dimensions

Evaluate changes across five distinct axes:
1. **Correctness & Contract Adherence:** Does the code satisfy the issue requirements? Do response types, status codes, and models match the spec?
2. **Test Completeness:**
   * Are both unit tests and integration tests included?
   * Are edge cases (nulls, empty collections, invalid inputs, boundary values) covered?
   * Are assertions specific, or do tests pass trivially?
3. **Architecture & Resource Safety:**
   * Proper disposal of unmanaged resources (`using` blocks / `IAsyncDisposable`).
   * No blocking async calls (`.Result`, `.Wait()`, or `GetAwaiter().GetResult()`).
   * Correct dependency injection lifetimes (`Scoped`, `Transient`, `Singleton`).
4. **Security & Validation:**
   * Input sanitization and model validation applied before domain logic runs.
   * No sensitive credentials or hardcoded keys exposed.
   * Every endpoint that reads or writes user data declares a named authorization policy, and the owner is resolved from the validated token rather than from a request ID, and a route with no policy is a finding rather than a reason to skip the check.
   * Private binary responses (images, exports, documents) set a private cache policy and disable content sniffing.
   * Upload and body limits are enforced before the body is bound to a model, not only inside the action.
   * A deleted, weakened or never-written security test is a finding: report the missing behaviour instead of accepting the probe's removal. For any security rule, the review must see a success case and the documented failure cases, including a 401 without credentials, a 403 without the required role or scope, and a caller who changes an id to reach another user's data.
5. **Code Style & Maintainability:**
   * Clean separation of concerns.
   * Consistent C# naming conventions (PascalCase for methods/properties, camelCase for parameters).

---

## 2. Review Findings Output Format

Always conclude the review with a Markdown table using this schema:

| ID | Category | Severity | File / Location | Description | Action Status |
|:---|:---|:---|:---|:---|:---|
| #1 | Testing | High | `tests/.../OrderTests.cs:42` | Missing negative test case for empty payload. | **Fixed** / **Deferred** |
| #2 | Performance | Medium | `src/.../OrderService.cs:18` | Synchronous `.Result` call on `Task` risks thread pool starvation. | **Fixed** / **Deferred** |
| #3 | Style | Low | `src/.../IOrderService.cs:7` | Parameter name doesn't match implementation. | **Fixed** / **Deferred** |

### Action Status Guidelines
* **Fixed:** Resolved directly in the PR before merge. Include a one-line note on the fix.
* **Deferred:** Out-of-scope for the milestone or low-impact. Provide a concrete justification why it is acceptable to defer (e.g., tracked in a future backlog item).

## Read-only review and dispatcher handoff
Inspect only; never edit source/tests, execute mutating commands, create comments/approvals or merge. Mark a finding Fixed only when the supplied diff/evidence verifies an implemented correction; suggestions remain unresolved/Deferred with justification. Return PASS/FAIL/BLOCKED and the required findings table directly to Dispatcher. Unresolved critical/high issues or unmet acceptance criteria prevent PASS. Dispatcher sends actionable findings to Implement, then repeats validation and review within its shared repair budget. Do not ask the user to approve patches or manually invoke the next stage; the human gate is the final draft PR. Automated review is not human signoff.
