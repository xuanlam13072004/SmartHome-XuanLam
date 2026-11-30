# Current SmartHome architecture

This repository has one active contract: Product Catalog V2 and database schema
version 215 (baseline 203 + incremental migrations in
`database/postgres/migrations`). There is no V1 compatibility layer.

## Authority boundaries

- ESP32 firmware (or Device Simulator) executes physical behavior, local safety
  policy, offline authentication and owns reported state.
- API Gateway owns accounts, permissions, ownership, protected-resource
  authorization, credential delivery jobs and remote operation intent.
- PostgreSQL is the source of truth for relational identity, authorization,
  Hub–Node topology and durable workflows/outboxes.
- MongoDB stores the published catalog, shadows, telemetry, events, incidents
  and temporary runtime projections.
- Redis carries caches, topology leases/routes, durable-stream deliveries and
  realtime fan-out. Redis is never the source of truth.

## MQTT identity

Every MQTT client authenticates; anonymous access is disabled. The broker is
EMQX; logins are rows of the PostgreSQL table `mqtt_accounts`. Devices (real
or virtual) log in with username = MAC and a per-device factory password, and
the broker ACL limits each device to `smarthome/<its MAC>/...`. Devices are
made through the factory API ("API xưởng"). Details:
[mqtt-security.md](mqtt-security.md).

## Load testing

The Device Simulator uses only the public API, the factory API and MQTT, with
its own database, so it can run on a second computer:
[load-testing.md](load-testing.md).

## Simulator environment model

What every virtual reading is made of (QCVN 02:2022 climate per region, kitchen,
garden, rain from the Gateway's weather, datasheet sensors, firmware
thresholds with their sources) and the device test scenarios:
[simulator-models.md](simulator-models.md).

## Account center

Profile, login sessions, device sharing, notifications and activity history:
[account-center.md](account-center.md).

## Rooms

Personal rooms per account, device placement, live room summaries and quick
controls: [rooms.md](rooms.md).

## Device charts

"Biểu đồ hoạt động" of a device: hourly or daily readings, events and
commands for 24 hours, 7 or 30 days, from the moment the viewer got the
device: [device-stats.md](device-stats.md).

## Scenes

Personal scenes ("Kịch bản"): ordered device operations run by the Gateway's
scene runner, with history and schedules; automations ("Tự động": device
state, event or time → scene and/or notification) and suggestions:
[scenes.md](scenes.md).

## Weather

The weather at the account's home (one of 63 fixed areas, the provinces
before the 2025 merger; never GPS) from Open-Meteo, all 63 refreshed every
30 minutes whatever the number of users (about 3,000 calls a day):
weather conditions in automations ("Nếu", never "Khi"), the assistant's
weather answers, the app's weather line; mock weather set in the Admin
Console for demos and tests: [weather.md](weather.md).

## Voice, assistant and plans

- Voice verification ("Giọng nói"): 1:1 check that a recording is the account
  owner's live voice — ECAPA-TDNN, per-profile RawNet2 anti-spoofing, AS-norm,
  temporary lock — in the Python `voice-service`, reached only by the Gateway:
  [voice.md](voice.md).
- Assistant ("Trợ lý"): general chat plus home control; Gemini only proposes
  commands through functions over short ids, the Gateway checks each one and
  runs it through the normal device/scene paths; spoken commands need the
  verified voice; answers about the home's past from facts the server looks
  up (each number checked) and about the weather at home from the forecast;
  monthly token allowance per plan: [assistant.md](assistant.md).
- Payments: VietQR transfers confirmed by the SePay webhook or by staff (Admin
  Console, CLI) after the customer's "Tôi đã chuyển khoản"; a paid order extends the account's plan:
  [payments.md](payments.md).
- Push notifications: alerts, automation and security notices, payments,
  sharing and plan reminders reach phones with the app closed (FCM HTTP v1,
  tokens tied to sessions, one sender across Gateways): [push.md](push.md).
- Load testing and measurements: Prometheus metrics on internal ports,
  optional Prometheus + Grafana with a ready dashboard, and the simulator's
  end-to-end probes (commands app → device → result, app reads):
  [load-testing.md](load-testing.md).

## Administration

The Admin Console (`admin-console/`), the company's internal web app: staff
accounts (one root, sub-admins with the permissions the root ticks), system
numbers, customer accounts (lock, sign out, give a plan), payments, assistant
usage, every change with a reason in a log, and the Device Simulator as one
of its sections. Open on this computer (or the LAN), never through the tunnel;
it reaches the Gateway's /admin API inside Docker with a server-held key:
[admin.md](admin.md).

## Security camera

`prod_security_camera` (virtual first: the Simulator camera uses the browser's
webcam and microphone, H.264 + AAC in fMP4), recordings on its own (virtual) SD
card, live and playback as HLS through `media-relay-service` behind sessions
the Gateway authorizes, deletion rules and limits:
[camera-contract.md](camera-contract.md) (decided 2026-11-04, implemented;
remaining: the one-time Cloudflare account steps for viewing from outside, a
camera load test, real hardware).

## Hub–Node

A network is identified by an opaque fingerprint under one owner. The first
claimed member has the highest election priority; later members receive
increasing join ranks. Backend elects exactly one active Hub per network and
publishes a monotonic topology epoch. Nodes normally relay through the active
Hub. When the Hub lease is unavailable, Nodes use direct MQTT fallback without
changing Product behavior, then return to relay after a valid newer assignment.
All downlink and ACK traffic is fenced by target, network, epoch and route.

**Which network a device is in.** A device with a Hub–Node radio reports the
local network it is on: `network_fingerprint` in `device.presence.v2`, a
sha256 the device computes from its local network (never the Wi-Fi name,
password or modem identifiers). Devices of one owner reporting the same
fingerprint share one network; devices of different owners never do (networks
are keyed by owner). Never group by account alone: one owner may have several
houses, and a Hub only reaches Nodes on its own local network.

- **Before the claim** the device has no assignment, so its presence has no
  `transport`. MQTT Worker keeps the fingerprint
  (`device:reported_network:<MAC>`, 7 days, only from the device's own topic)
  and does nothing else (no owner, no online state). The claim uses, in order:
  the device's report, a `network_fingerprint` sent with the claim (Simulator
  runs), else a network of its own. So a device scanned from its QR label
  joins the owner's network for its local network at once.
- **Once claimed** the device keeps reporting it. MQTT Worker compares it with
  the network's fingerprint in the topology cache; when they differ it
  publishes `device.network.reported` (once per device every 30 s), and the
  Topology Coordinator moves the device (`moveTopologyMembership`): the
  network it leaves elects its next member as Hub (or empties), the one it
  joins takes it as the next member (Hub when it has nobody). Both get a new
  epoch and an outbox event with `change.type = 'move'`, which is not an
  unpair: owner, shadows and history stay. This covers a device claimed
  before it was switched on and a device taken to another house. Firmware
  accepts an assignment of another network whatever its epoch.
- **Never grouped**: a Product without `hub_node` (the camera) reports no
  fingerprint and always has a network of its own; so does firmware without a
  radio adapter (the ESP32 reference firmware today), since a Node it cannot
  reach would go silent and its commands would fail at the Hub. Each such
  device is the Hub of its own network.
- Unpair forgets the reported network; the next claim waits for a new report.
- Simulator: run devices report the fingerprint they were claimed with;
  factory devices report one virtual home network
  (`FACTORY_HOME_NETWORK_FINGERPRINT`), so the devices one account scans from
  QR labels form one network, like devices of one real house.

Unpair releases the factory claim, removes the membership, elects the next Hub
when necessary and applies topology/shadow outboxes before returning. It also
purges device-scoped shadows, telemetry, events, incidents, active operations
and ingest receipts so a later owner cannot inherit the previous owner's data.
Simulator cleanup calls this same API path before deleting its generated
account and factory record.

## Remote operations

App requests a catalog-defined operation. Gateway validates membership,
permission, reauthentication, input and optional state version, commits the
operation plus outbox atomically, and MQTT Worker resolves the current route.
Only a device ACK or timeout makes the workflow terminal. An accepted operation
never fabricates reported state. The app and the assistant wait for that
answer (`GET /devices/:mac/operations/:id`): a refused command is put back on
screen with its reason.

Opening the door from afar needs the door PIN, checked by the door itself: the
Gateway seals what the user typed for the device and that one operation
(`context.access_proof`) and keeps no copy; remote and keypad attempts share
the door's attempts and lockout. Scenes never open the door:
[door-pin.md](door-pin.md).

## Protected resources and credentials

Camera streams/snapshots use short-lived resource sessions. Backend authorizes
the viewer; the device produces the resource. Session access tokens are stored
only as hashes.

PIN/face/RFID/fingerprint material never enters generic operations, shadows,
telemetry, events or logs (a door PIN typed for a remote unlock only travels
sealed, as above). Gateway hybrid-encrypts it with AES-256-GCM and wraps
the key using the device factory RSA public key. Only device firmware owns the
private key and can commit the credential to secure local storage. PostgreSQL
stores metadata and job status, never the material.
