# Signet Go: plan

Signet Go is the iOS port of [Signet](https://github.com/drchrispinnock/signet), the macOS Tezos
wallet. Android will be a separate port.

## Approach

`upstream/` is the Mac repository (`main`) as a git submodule, as in signet-gtk. Its
`Signet/Models`, `Signet/Services` and `Signet/ViewModels` are compiled **unchanged** into the iOS
app; the views are new, written for iPhone (navigation stacks and tabs, not menus and stacked
sheets), borrowing from upstream's SwiftUI views where they fit. The Xcode project is generated
by XcodeGen from `project.yml`, as upstream's is. Upstream's `SignetTests` should compile against
the iOS app as far as they do not test Mac-only code.

Upstream files that cannot build on iOS get replacements in this repository:

| Upstream | Why | Replacement |
|---|---|---|
| `PublicHTTPClient` | runs `/usr/bin/curl` via `Process` | Network.framework connection to the validated public IP, TLS SNI/hostname validation kept, same byte/time/slot limits |
| `LedgerHID` | IOKit USB HID | `LedgerBLE.swift`: CoreBluetooth transport (Nano X, Flex, Stax), same interface; not yet tested with a device |
| `ImageLoader`, `ArtworkCache`, `QRCode`, `Appearance` | `NSImage`, `NSApp` | UIKit equivalents |
| `QRScanner` (AVFoundation camera list, pasteboard) | macOS capture devices, `NSPasteboard` | AVFoundation `CameraScanner` (`QRScannerView.swift`), photos and `UIPasteboard` in `ScanQRView` |
| `DomainReminderService` (alert) | `NSAlert` on the main window | upstream's file is compiled; `DomainReminderAlert.swift` supplies its off-Mac hooks (`freeMainWindow`, `present`) with a `UIAlertController` once nothing is presented |
| AirGap signing panel (`presentPanel`/`closePanel`, upstream's hook off the Mac) | AppKit sheet | `AirGapPanel.swift`: a window of its own above the sheets |
| `RecoverySheetPrinter.print` | `NSPrintOperation` | `RecoverySheetPrinting.swift`: the same PDF through `UIPrintInteractionController` |
| `UpdaterService` | Sparkle | none: TestFlight / App Store |

## Features

Status (2026-11-14): everything below except Secure Enclave is built (Ledger over Bluetooth is
written but not yet tried with a device); see "Where things stand" for what is next. Expert mode
(Settings) shows multisig, baking, governance and proof of possession. Live Shadownet,
Quantumnet and Etherlink tests for send, staking, dApps, bridge, alias linking and multisig pass
on the iOS simulator.

| Area | Phase |
|---|---|
| Create (tz1 to tz5), import (phrase, secret key, fundraiser), session-only paper keys, export, rename, forget | v1 |
| Address book, TzProfiles, `.tez` domains, avatars | v1 |
| Send, Receive (QR), camera QR scanning (addresses, dApp pairing) | v1 |
| Balances with staking breakdown, tokens, activity, NFT grid | v1 |
| Delegate and stake | v1 |
| Networks, custom node, node status, faucet (test networks behind a setting) | v1 |
| dApps (Octez Connect): pairing code, QR, `signet://` links; relay in the foreground only | v1 |
| Etherlink: balance, receive alias, send on layer 2, bridge deposit | v1 or v1.1 |
| NFT transfer, burn, download (to Photos/Files) | v1.1 |
| Expert mode: multisig, baking, governance (layer 1 and Etherlink), proof of possession | later |
| Ledger over Bluetooth | later |
| App lock (Face ID / passcode, grace period) and app-switcher privacy cover | v1 |
| Version from git: numeric tag as the version, commit count as the build | v1 |
| Secure Enclave (secret wrapping, tz3 device keys) | after the Mac version has it |
| Upstream to 567f33a (30 November 2026): Scan QR code (camera, photo, clipboard; keys over several codes; AirGap Vault accounts), with a **QR shortcut left of the ••• menu** (iOS only) | v1 |
| Domains tab, domain transfers, expiry reminders (alert in the app, dashboard notice); fungible token transfers; Move assets | v1 |
| AirGap Vault accounts and signing (panel above the sheets) | v1 |
| Etherlink → Tezos slow withdrawals; Etherlink 8.0 EVM alias in Receive | v1 |
| Remembered passwords (Settings > Passwords; forgotten when the device locks), recovery sheet printing, experimental Layer 2 branding / layer marks / consolidated balances | v1 |

**Not included:**

- **Buy** (Mt Pelerin, `BuySheet`, `BuyWebView`): never built into a view. `BuyProvider`,
  `MtPelerin` and `WalletViewModel.buyURL` stay compiled but unreachable.
- **TzEL shielded transactions.** For now option (a): upstream's shielded code is compiled
  (it is threaded through `WalletViewModel`, `ChainService`, `Network`, `AppStateStore` and the
  bridge's `tzel.js`/`shield.js`) but no shielded view exists and shielded transactions are never
  enabled; a test must assert that `shieldedEnabled` stays off on every network. Later, option
  (b): an upstream refactor putting TzEL behind a compilation condition (state out of
  `WalletViewModel` into its own object, the `ChainService` deposit/burn calls into a separate
  protocol, a bridge bundle built without `tzel.js`/`shield.js`), so it is not in the iOS binary.
  TzEL is still changing, which argues for doing that refactor before it grows further.
- **Connect Remote Signer**: not expected on a phone, so there is no entry point. Upstream's
  remote-signer code is compiled (the model carries it), so an account that comes with one in an
  imported octez wallet still signs and is tagged "Remote signer".
- **Getting Started** (the book's chapter bundled in the Mac app): written for the Mac and walks
  through Buy, so the iOS app links the website instead. "Arrange NFTs by address" does not apply
  (downloads go to Photos or Files).
- Wallet directory switching, `~/.signet_backups` generations (the device backup and Export wallet
  replace them), importing `~/.tezos-client`, Sparkle.

## Keys and recovery

Keys behave as they do in Signet on the Mac; the iPhone's backup plays the part of the Mac's
backups.

- Wallet files stay in octez-client's format (upstream's `TezosClientStore`, unchanged) inside
  the app container (`Library/Application Support/Signet`), with Data Protection `complete`, and **included in
  the device's iCloud / computer backup** (`WalletDirectory`), as `~/.signet` is in the Mac's.
  A backup is protected by Apple's encryption, end to end with Advanced Data Protection on.
- **Mainnet keys on the device are always encrypted** (octez `encrypted:`, as upstream writes
  them), with a password of at least 12 characters (`KeyPolicy`): in a backup, the password is
  what protects the key. Test-network keys may be clear. Session-only paper keys never reach
  the disk. The rule is enforced in the Create and Import screens, the only places keys are
  written; upstream's view model does not know it.
- **Create account**, as on the Mac: a random key of any supported type, tz1 to tz5 (upstream's
  `createWallet`). On mainnet the screen then offers Export wallet.
- **Optionally, a recovery phrase** for tz1 to tz3: shown once, three words checked. Made in
  Swift (`RecoveryPhrase`: system randomness, SHA-256 checksum, the BIP39 English list) so the
  entropy never passes through JavaScript; the key comes from upstream's `keyFromMnemonic` at
  44'/1729'/0'/0' and restores in any BIP39 Tezos wallet. tz4 and tz5 have no standard phrase
  derivation and are not offered one. A candidate to move upstream.
- **Export wallet** saves the octez files (keys and contract aliases, one locked snapshot) as a
  folder through Files, for octez-client, Signet on the Mac, or Import.
- Recovery paths: the device backup; an exported wallet; the phrase, where one was made.
- Later: iCloud Keychain (end-to-end encrypted even without Advanced Data Protection, syncs
  without a full restore) as a further home for encrypted keys. Face ID / passcode can unlock
  the password from the Keychain (this device only) so it need not be typed each time.
- **Secure Enclave: not yet. It is done in the Mac version first**, then adopted here through
  upstream. Two parts: wrapping stored secrets with an Enclave P-256 key, and Enclave device
  keys (tz3 signed inside the Enclave, never exportable, recoverable only through a multisig
  with a phrase key as co-signer).

## Where things stand (2026-11-30)

`upstream/` points at upstream `main` 4405915 (165 commits on from 313fd83, then the
`claude@portable` merge): every feature the Mac app gained since is ported (table above). All 507
unit tests and the three UI tests pass on the
iOS 27.2 simulator (iPhone 18 Pro; Xcode 27.2 needed `sudo xcodebuild -runFirstLaunch` first).

New on iOS with this bump:

- Toolbar: a **Scan QR code** button just left of the ••• menu (`ScanQRShortcutUITests`); also in
  the menu and on the welcome screen ("Import from QR code"). Routing after the scan is upstream's
  `routePendingScan`, turned into the one `Sheet` by `RootView.routeAfterDismiss`.
- Ported by `scripts/port-views.py`: Move assets, Transfer token, Transfer domain,
  Add AirGap account, `PasswordField`, `RecoverySheet`. Hand-written: `ScanQRView`,
  `DomainViews` (Domains tab, expiring-names notice), Bridge withdrawals, Receive's 8.0 alias,
  Settings' Passwords / Notifications / Experimental sections, header tags (Ledger, AirGap, Remote signer).
- `SignetGoApp` is now `SignetApp`, upstream's name, which shared code calls (`isTestHost`), so
  `TestHostIsolationTests` compiles here.
- Info.plist: `NSAllowsLocalNetworking` and a local network usage string, so plain HTTP reaches
  a local node as upstream's `EndpointPolicy` allows.

TestFlight: bundle id `org.signetwallet.signet.go` (was `org.tezos.signet.go`; a phone with
the old development build keeps it as a separate app). `v0.1` is tagged and uploaded with
`scripts/testflight.sh`. Also new: `DAppBackgroundRelay` keeps Octez Connect listening for
iOS's background time after Signet Go leaves the foreground (a pairing link from Safari) and
announces a request by a local notification; `PrivacyInfo.xcprivacy` (no tracking, no data
collected; UserDefaults and file timestamps).

Tried on the iPhone: Scan QR code imported a key. The scanner is AVFoundation (a capture session
with a QR metadata output): VisionKit's `DataScannerViewController` ran the camera but drew no
picture inside a sheet on the device. Mainnet imports still require a password (`KeyPolicy`), as
decided; the Secure Enclave work (`ENCLAVE.md`) is what should make that painless.

Not tried on a device: the camera scanner in continuous mode (animated AirGap codes, several
recovery-sheet codes at once), AirGap signing, printing.

Next, in order:

1. On the iPhone: the Scan shortcut with a real pairing code, an address and a printed recovery
   sheet; Domains tab and a reminder on mainnet; a Shadownet withdrawal from Etherlink.
2. Still open from before: the "Watch an address" typing report (UI tests pass on the
   simulator; ask which way it was opened and whether a hardware keyboard is paired), the app
   lock on the phone, Face ID for key passwords (waits on `ENCLAVE.md`), polish (launch screen, iPad, Dynamic Type), Ledger over
   Bluetooth with a device.

## Upstream changes needed

None outstanding: `claude@portable` (merged in 4405915) guarded `Layer2BrandingTests`' AppKit
import and gave `DomainReminderService` its off-Mac hooks. The first set (iOS wallet folder in `TezosClientStore`, the process-based
lock tests kept off iOS, the first `SIGNET_NO_SHIELDED` use in a test) landed on upstream `main`
in 313fd83.

Wanted next, so the port need not copy code:

- `ImageLoader` / `ArtworkCache` (and the tests that draw images) on a `PlatformImage`
  typealias (`NSImage` / `UIImage`) rather than `NSImage` directly.
- `PublicHTTPClient`: split the curl transport from the policy (`configuration`, `decode`,
  redirects, gate) so iOS supplies only a Network.framework transport and
  `AuditRepairTests` run here.

Upstream tests not yet compiled here: `ArtworkPolicyTests`, `AvatarTests`, `NFTTests`,
`AuditRepairTests` (waiting on the two items above); `QRCodeTests`, `TestHostIsolationTests`,
`ArtworkCacheTests` (Mac-only code); `UpdaterTests`, `BuyWebViewTests`, `MtPelerinTests`
(never included); `WalletLockMeasurementTests` (opt-in benchmark using python3).

## Open

- App Store: guideline 3.1.5(b) wants wallet apps from developers enrolled as an organization;
  the current account is an individual. TestFlight first; settle enrolment before review.
- TzEL refactor upstream (see above).
- Desktop ↔ mobile (on hold until the iOS app works on devices). Proposed: first a one-off
  migration file (`.signetwallet`: the octez files sealed with a transfer password, carried by
  AirDrop/Files, merged with upstream's `TezosClientStore.importWallets`, Export/Import added
  upstream for Mac and GTK too; dApp sessions and the operation journal stay per device);
  later, ongoing sync of non-secret data (address book, contracts, multisig proposals) and keys
  through iCloud Keychain. Not iCloud Drive over `.signet` itself: its lock and journal assume
  one writer.
