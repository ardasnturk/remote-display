# Security

Please report vulnerabilities through [GitHub's private reporting](https://github.com/ardasnturk/remote-display/security/advisories/new).

Remote Display gives a paired device control of the Mac's mouse and keyboard, so
pairing and the encrypted channel are the parts that matter most:

* Pairing needs a one-time token from the QR code, valid for five minutes.
* Every connection is `Noise_IK_25519_ChaChaPoly_SHA256`. The device knows the Mac's
  key from the QR code; the Mac accepts only keys it paired with.
* Frames carry a counter, and a frame out of order closes the connection.
* Private keys stay in the Keychain on each device. The list of paired devices is
  in `~/Library/Application Support/RemoteDisplay/devices.json` (mode 0600).
* The hub for Remote Code listens on 127.0.0.1 only and needs the token from
  `control.json` (mode 0600).
* A Mac's password for unlocking is optional. It is kept only in the Keychain of the
  iPhone or iPad, behind Face ID or Touch ID, and is sent only over the encrypted
  channel. The Mac types it only at its lock screen, once, and never stores it.
* Removing a device in the Mac's menu revokes it at once.
