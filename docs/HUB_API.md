# Hub API (for Remote Code)

Remote Display for Mac runs a small HTTP API so that
[Remote Code](https://github.com/ardasnturk/remote-code) can offer it as a tab.
It listens on `127.0.0.1` only, on a port the system picks.

## Finding it

`~/Library/Application Support/RemoteDisplay/control.json`, mode 0600, written
when the app starts:

```json
{ "version": 1, "port": 51234, "token": "<64 hex characters>", "pid": 4242 }
```

Every request needs `Authorization: Bearer <token>`. Without it the answer is
`401 {"error":"unauthorized"}`.

If the file is missing, or the port doesn't answer, the app isn't running.
Remote Code opens it with `open -g -a "Remote Display"`: macOS grants Screen
Recording and Accessibility to the app, so a helper tool started by Remote Code
couldn't capture or control anything.

## Endpoints

### `GET /v1/status`

```json
{ "api": 1, "version": "0.1.0", "macName": "Arda's MacBook Pro", "macId": "…",
  "port": 47900, "screenRecording": true, "accessibility": true, "devices": 2 }
```

`port` is the stream port the devices connect to (null while it starts).

### `POST /v1/pair`

Answers a fresh pairing payload: the same JSON as in the QR code (see
[PROTOCOL.md](PROTOCOL.md#pairing-code)), with a new one-time token valid for five
minutes. Remote Code sends it to the phone through its own encrypted channel; the
phone then pairs with Remote Display directly.

### `POST /v1/permissions`

Opens the next missing permission on the Mac (Screen Recording first, then
Accessibility) so the person can allow it. Answers `{"ok":true}`.

## Versioning

`version` in `control.json` and `api` in the status are the hub API version.
A breaking change raises it; new fields and endpoints don't.
