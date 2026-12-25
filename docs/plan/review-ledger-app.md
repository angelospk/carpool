# Review ledger: app_flutter (findings lib-1 to lib-19)

Tests for the fixed ones: `app_flutter/test/ui/review_lib_test.dart`, `app_flutter/test/platform/device_voice_test.dart`.

- lib-1: disagreed. `_edit` passes `keep: route.terms` (my_routes_screen.dart), `withNudge` copies `terms`, and `_termKeys` holds `group_id` and `visibility` (models.dart).
- lib-2: fixed. `read` and `clear` go through the same queue as writes, so a pruning read cannot write an erased copy back.
- lib-3: disagreed. `Api._send` sends a `Uint8List` as raw bytes with `image/png` or `image/jpeg` (api.dart).
- lib-4: fixed. The UI was already gated by `hasGreek`, but the package falls back to the networked recogniser if on-device recognition goes away later; `listen` now asks again.
- lib-5: fixed. `stop` now calls off a pending start in the recogniser, the speaker and `VoiceService` (`stopListening`).
- lib-6: fixed. Channel writes are one at a time and each builds on the last choice.
- lib-7: fixed. A poll tick is skipped while a read is pending.
- lib-8: fixed. A late reveal for a request no longer on screen is dropped.
- lib-9: fixed. The price is per seat; the passenger now sees share and ceiling times their seats.
- lib-10: disagreed. share_plus 13.3.1 uses the centre of the view when the origin is empty on iPad (FPPSharePlusPlugin.m:435-442). Not run on an iPad.
- lib-11: disagreed. `offerNotify` catches every `audience` failure; `NotifyScreen` keeps its own errors (notify_screen.dart:15-26).
- lib-12: fixed. With the back seats down the seat stepper stops at 1.
- lib-13: disagreed. `handleCreateRequest` returns the open request under an advisory lock and asks again only when no ask is pending (request_handlers.go).
- lib-14: fixed. A failed save no longer reloads over newer edits.
- lib-15: fixed. Queued rule saves run after the screen is left, but not under another account.
- lib-16: fixed. A car lookup for a retyped plate is dropped.
- lib-17: fixed. A connectivity failure on refresh switches a passenger to the phone's copy.
- lib-18: fixed. Queued messages stop when the account changes.
- lib-19: fixed. The driver's boarding buttons use each passenger's pickup time.
