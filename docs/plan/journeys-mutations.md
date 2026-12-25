# Can each journey fail?

Checked 2026-12-26. Each break was made alone in the server code, the journey was
run (`scripts/journeys.sh --name A<n>`), and the file was restored with
`git checkout`. All seven pass on unbroken code.

| Journey | Break (file:line, what) | Observed failure (`journeys_test.dart`) |
|---|---|---|
| A1 sign up and in | `internal/auth/session.go:193` `Revoke` returns nil, so sign-out revokes nothing | **Green at first.** Now: expected 401, got `Me` (:33) |
| A2 publish, ask, accept | `internal/asks/accept.go:506` accept no longer sets the request to `matched` | **Green at first.** Now: `myRequests` expected empty, got one `OpenRequest` (:87) |
| A3 another meeting point | `internal/asks/proposal.go:141` accepted proposal books without the new point | pickup expected `AEGEAN`, got `Αλεξανδρούπολη` (:128 before the edit) |
| A4 the day of the trip | `internal/settle/settle.go:111` settling writes no final price | `finalPriceEur` expected not null, got null (:169 before the edit) |
| A5 restricted rider | `internal/match/gross.go:355` search ignores the answer of `ride_allowed` | cars expected empty, got one `CarOption` (:199 before the edit) |
| A5 block (second half) | `internal/match/gross.go:340` search ignores `blocks` | cars expected empty, got one `CarOption` (:212 before the edit) |
| A6 guest from a QR | `internal/guest/driver.go:148` any guest code is accepted | expected 409 `guest_code`, the call succeeded (:277 before the edit) |
| A7 cancel and delete | `internal/account/account.go:205` deleting a driver does not call off their departures | passenger's upcoming trips expected empty, got one (:308 before the edit) |

## Added assertions

- A1: a kept copy of the refresh token must get 401 after sign-out. The old check
  passed because the app forgets its own tokens, whatever the server does.
- A2: after the accept, the request leaves `myRequests`. The request status
  endpoint said `matched` even with the request row left open.

## Limit

One break per journey (two for A5). This shows that each journey can fail, not
that it catches every fault in what it walks through.

In a git worktree where `go build` cannot read VCS status, run the script with
`GOFLAGS=-buildvcs=false`.
