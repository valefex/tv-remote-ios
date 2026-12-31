# Mock TVs

Two small Python scripts that behave like a Samsung (Tizen) and an LG (webOS) TV,
so you can test the app in the iOS Simulator without a real TV. Python 3 standard library only.

## Setup

Both mocks need a self-signed certificate for their encrypted port. Create one once
(the `.pem` files are ignored by git):

```sh
cd Tools/mock-tv
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=mock-tv" -keyout key.pem -out cert.pem
```

## Run

Use your Mac's Wi-Fi IP (`ipconfig getifaddr en0`). The Simulator shares the Mac's network,
so the app finds the mocks with its normal search.

```sh
python3 mock_samsung.py "$(ipconfig getifaddr en0)"   # ports 8001 and 8002
python3 mock_lg.py "$(ipconfig getifaddr en0)"        # ports 3000 and 3001
```

Both print every command they receive, for example `KEY_MENU` or `type:button name:DOWN`.

## What they simulate

| | Samsung | LG |
|---|---|---|
| Discovery | `GET /api/v2/` on port 8001 | `hello` on port 3001/3000 |
| Pairing | 4-second "Allow?" prompt, then token `12345678` | 4-second prompt, then client key |
| Saved pairing | Token is accepted without a prompt | Client key is accepted without a prompt |
| Commands | Keys, text input, app launch, installed apps | Pointer socket buttons, SSAP requests, apps, inputs, system info |
