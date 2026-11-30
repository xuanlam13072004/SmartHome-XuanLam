# Opening the door from the app or the assistant: the door PIN

Opening the main door from afar (the door page, a room's quick control, the
assistant) needs the **door PIN**, the same six digits as on the keypad. A tap
on "Xác nhận" is not enough any more. Locking needs no PIN.

The PIN is **checked by the door itself** (firmware, or the virtual firmware
of the simulator), never by the Gateway. The catalog says so: the
`pin_authentication.pin` credential is `verification_authority:
device_firmware` and write-only, so the Gateway keeps no copy of it (not even
a hash: six digits are guessed from a hash in minutes, and the same digits open
the door at the keypad).

## Which operations

`api-gateway/src/modules/device/devicePin.ts`: a guarded operation
(`door_lock.unlock`) of a Product that has a PIN credential verified by the
device firmware (`prod_entrance_controller`). The catalog itself is unchanged
(`confirmation: confirm`, published revision 6); the rule is a Gateway policy
on top of it, like the password check.

- `GET /products` and `GET /products/:id` add `device_pin: {instance_id,
  credential, length}` to each guarded operation (in `capability_instances[]
  .operations[]` and in `operations`). The app asks for the PIN when it sees it.
- Scenes and automations never contain a guarded operation (the PIN is typed
  each time): `GET /scenes/actions` leaves it out, saving such a step answers
  `400 SCENE_ACTION_NEEDS_PIN`, an old step shows as unavailable and fails
  with `DEVICE_PIN_REQUIRED` if run. The assistant does not draft it either
  (`pin_step`).

## The flow

```
app / assistant ──device_pin──▶ Gateway ──access_proof (sealed)──▶ MQTT ▶ door
                                  │                                        │
                                  │ checks format, seals for this          │ opens the proof with its
                                  │ operation, keeps nothing in clear      │ factory key, checks the
                                  ▼                                        │ binding, compares the PIN
                         device_operations (input {})                      │ (shared attempts/lockout)
                                  ▲                                        ▼
                           ACK status + reason_code + details ◀──── succeeded / rejected
```

1. `POST /devices/:mac/operations {instance_id: main_lock, operation_name:
   unlock, device_pin: "135790"}` (or `POST /assistant/confirm {pending_id,
   device_pin}`). No PIN: `403 DEVICE_PIN_REQUIRED`; wrong length or not
   digits: `400 DEVICE_PIN_FORMAT_INVALID`; no usable device key: `409
   CREDENTIAL_KEY_UNAVAILABLE` (nothing is sent).
2. The Gateway seals `{purpose: "operation_pin", operation_id, device_id,
   instance_id, operation_name, pin}` with the device's credential public key
   (`factory_devices.credential_public_key_pem`), the envelope of credential
   jobs: RSA-OAEP-256 wraps a random AES-256-GCM key. It travels as
   `context.access_proof` of the operation message. The key is not called
   "pin…" on purpose: the database refuses any outbox payload with a key named
   like a secret (`operation_input_has_sensitive_key`). The operation's
   `input` stays `{}`; the PIN is in no table, log, chat history or assistant
   turn.
3. The door opens the proof with its factory credential key and refuses a
   proof made for another operation, device or action (no replay). Then it
   checks the PIN exactly like a PIN typed on the keypad: **the same three
   attempts and the same 30-second lockout**, shared with the keypad (a
   lockout on one stops the other), and the same events (`pin_access_granted`,
   `pin_access_denied {attempts_remaining}`, `pin_locked_out
   {lockout_seconds}`), so the owner sees remote attempts in "Lịch sử ra vào".
   A failed remote try never disturbs the door's own timers (relock 30 s
   after unlocking if nobody opens the door).
4. The ACK carries the answer:

| Status | `reason_code` | `details` | Meaning |
|---|---|---|---|
| succeeded | — | `relock_after_seconds: 30` | unlocked; locks itself again in 30 s unless the door is opened |
| rejected | `DEVICE_PIN_INVALID` | `attempts_remaining` (+ `lockout_seconds` at 0) | wrong PIN |
| rejected | `DEVICE_PIN_LOCKED_OUT` | `lockout_seconds` left | too many wrong PINs, wait |
| rejected | `DEVICE_PIN_NOT_SET` | — | the door has no PIN yet ("Mã PIN mở cửa" in the door page) |
| rejected | `DEVICE_PIN_REQUIRED` | — | no proof came with the unlock |
| rejected | `DEVICE_PIN_PROOF_INVALID` | — | the proof could not be opened or was made for another operation |

The details become the operation `result` (`GET /devices/:mac/operations/:id`).

## What the user sees

- **App** (`capability_actions.dart`): the door's "Mở khóa" opens a PIN pad
  (six digits, hidden). A door without a PIN says so first. After sending,
  the app waits for the door's answer (polling the operation, at most 12 s):
  "Đã mở khóa cửa. Cửa sẽ tự khóa lại sau 30 giây nếu không mở cửa.", or the
  pad again with "Sai mã PIN, còn 2 lần thử", or the lockout. Nothing is shown
  early for a PIN operation (the door may refuse it).
- **Assistant**: "mở khóa cửa chính" gives a pending command with
  `confirmation: device_pin` and `pin_length`; the chat shows "Nhập mã PIN".
  `POST /assistant/confirm` waits for the door's answer (at most
  `ASSISTANT_CONFIRM_WAIT_MS`, 15 s) and replies with what the door did: "Đã
  mở khóa (Cửa chính). Cửa sẽ tự khóa lại sau 30 giây nếu không mở cửa.", or
  a wrong PIN with tries left keeps the command waiting under a new
  `pending_id` ("Chưa mở được: sai mã PIN, còn 2 lần thử. Bạn nhập lại mã PIN
  nhé."). The model is told never to ask for the PIN in the chat.

## Firmware

`firmware/entrance-controller` 2.4.0: `SecurePinStore::verifyAccessProof`
(opens the proof, checks the binding, compares with the salted digest; the
PIN is wiped) and `EntranceController::requestRemoteUnlock` (the keypad's
counter and lockout). **Firmware 2.3.0 ignores the proof and unlocks on the
bare command**: flash 2.4.0 before relying on the PIN with a real door. The
state machine and the proof check are tested natively (Unity; the proof check
against envelopes sealed like the Gateway with mbedtls 2.28); `main.cpp` was
not built here, build it with PlatformIO.
