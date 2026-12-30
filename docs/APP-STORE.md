# NetIsland on the Mac App Store

Status as of 2026-12-30. The direct (Developer ID, notarized) release keeps
self-updating through GitHub Releases. The App Store edition is the same app
with the sandbox on and the few features the sandbox forbids removed.

## What the App Sandbox does to this app — measured, not assumed

Each row was run on this Mac (macOS 27.3) with `com.apple.security.app-sandbox`
plus the store build's entitlements: network client, user-selected files, and
(since 2026-12-28) Location, which a sandboxed app needs even to be asked
for the Wi-Fi network name. The build used is the one `tools/build_store.sh`
produces; the self-test rows are from `NI_SANDBOX=1 tools/selftest.sh`.

| Area | In the sandbox | Evidence |
| --- | --- | --- |
| Interface byte counters (`sysctl`) | Works | `counters carry traffic` passes in the self-test |
| Window list (`CGWindowListCopyWindowInfo`) | **Works** — other apps' windows, bounds, layer, and owner names are returned. Fullscreen detection is unaffected. | A bundled probe: `CGWindowList: 12 on-screen windows, own = 0, layer0 = 6` including Chrome and Window Server |
| Accessibility reads of other apps | **Blocked.** `AXUIElementCopyAttributeValue` returns `-25204` (`cannotComplete`) although `AXIsProcessTrusted()` is `true`. | Measured 2026-12-27. Nothing uses it any more: the notch window and the menu-bar dodging that needed it are gone. |
| External tool that needs a daemon (`ipconfig`) | Blocked: exits 1 with no output | The self-test skips the `ipconfig` cross-check in the sandbox and says so |
| External tool that only transforms files (`ditto`) | Works | The diagnostics zip is written in the sandboxed self-test |
| `~/Library/Logs/DiagnosticReports` | **Denied** in both the container and the real home path | Probe: `list …: DENIED` |
| CoreWLAN (RSSI, noise, channel, Tx rate) | **Works** | Probe: `rssi: -49, noise: -90, txRate: 648.0, channel: 36` |
| Wi-Fi SSID | `nil` unless Location is granted; same outside the sandbox | Probe: `ssid: nil`. With the Location entitlement and a grant, not yet measured on a real install. |
| `/tmp` read and write | Denied; the app's home is its container | Probe: `list /tmp: DENIED`, `write /tmp: DENIED` |
| Live Activities | `ActivityAuthorizationInfo().areActivitiesEnabled == true` | Self-test emit in the sandboxed run |
| Settings, usage ledger, the capsule's payload and notices, notifications, launch at login | Self-test passes | 101 of 101 checks in the sandboxed self-test (2026-12-28). The direct build has 105: two are the updater's, one cycles the breakdown tabs that the store build pins to Route, and one is the `ipconfig` cross-check the sandbox skips. |

No sandbox denial is recorded in the unified log in this environment; the
rows above come from return values, not from log messages.

## What the store edition therefore does not offer

- **Per-app, per-domain, and per-protocol traffic breakdown.** Compiled out
  by `APP_STORE=1`: `nettop` needs process information the sandbox denies.
  The Route breakdown stays; the capsule's panel shows no tab bar without
  the others, so no tab is a dead end.
- **Self-update.** Forbidden by guideline 2.4.5(vii). `APP_STORE=1` compiles
  out `UpdateCenter` and never writes a feed URL; updates come from the App
  Store.
- **Crash reports in the diagnostics zip.** The folder is not readable from
  the sandbox, so the note in the zip says so instead of implying there were
  no crashes.

Everything else is unchanged: counters, window-list fullscreen detection,
the capsule and its panel, usage history, units, local notifications, launch
at login, and the Wi-Fi details.

## Building

```sh
# The sandboxed app, at .build/store/NetIsland.app by default.
tools/build_store.sh

# The installer package for App Store Connect (needs the installer certificate).
tools/build_store.sh --pkg
```

- `VERSION=0.6.1` sets the marketing version.
- `BUILD=0.6.1` sets the build number of a store build. The default is the
  version itself, and the extension carries the same version and build
  numbers as the app; App Store Connect warns otherwise (altool 90473).
- `NI_APP_DIR=…` puts the bundle somewhere else than `.build/store`.
- `MAS_SIGN_IDENTITY=…` overrides the app signing identity.
- `MAS_INSTALLER_IDENTITY=…` overrides the package signing identity.

The script verifies the entitlements are present (App Sandbox, network
client, user-selected files, Location), the privacy manifest is in the
bundle, there is no update feed URL and no updater code, and the signature
is valid.

`NetIsland-entitlements.plist` carries Location since 2026-12-28: a sandboxed
app is asked for Location permission only with that entitlement, and macOS
hands out no Wi-Fi network name without the permission. Location is in the
class of unrestricted entitlements, so the profile did not change; App Store
Connect's validation at upload is the final word.

### Testing the sandboxed build

```sh
NI_SANDBOX=1 NI_APP="$PWD/.build/store/NetIsland.app" tools/selftest.sh
```

`NI_SANDBOX=1` makes the run test the sandbox as the sandbox has it. The
script copies the bundle to a hermetic copy (`tools/hermetic-copy.sh`: its own
bundle identifier, `com.nux.netisland.automation`, so its own container and
Settings domain) and signs that copy ad hoc with `NetIsland-entitlements.plist`
plus one temporary exception, for the result file alone (both spellings of
its path). macOS creates the copy's container, `~/Library/Containers/
com.nux.netisland.automation`, on the first run. Without `NI_SANDBOX=1` the
copy is signed with no entitlements at all and runs outside the sandbox,
whatever the build was signed with — that is right for a direct build and
proves nothing about a store build.

Ship the store entitlements only, never the exception. In the sandbox the
self-test skips the `ipconfig` cross-check and says so. To confirm a run was
sandboxed, look for that `SKIP` line in the result file.

Reading the Wi-Fi network name with Location granted has not been measured
inside the sandbox: it needs a real install of the store build and a person
answering the prompt. Nor has the capsule being asked for again when the
screen is unlocked: the self-test calls `notePersonReturned()` itself, and
whether the sandbox delivers the two workspace notifications that trigger
it is only seen by a real install.

### Uploading

```sh
xcrun iTMSTransporter -m upload -asset .release/store/NetIsland-<version>.pkg \
  -apiKey "$(cat ~/.netisland/asc-key-id)" -apiIssuer "$(cat ~/.netisland/asc-issuer-id)"
```

The build appears in App Store Connect under TestFlight once Apple has
processed it, usually within minutes. `xcrun altool --upload-app` is the
older equivalent.

## Signing material

Created on 2026-12-27 through the App Store Connect API (`tools/asc.mjs`).
The private keys are `~/.netisland/apple-distribution.key` and
`~/.netisland/mac-installer.key`, mode 0600, and never leave this Mac.

| Purpose | Identity name | Notes |
| --- | --- | --- |
| Sign the app for the store | `Apple Distribution: Chao Yang (53QUM8BL24)` | Expires 2027-12-27 |
| Sign the installer package | `3rd Party Mac Developer Installer: Chao Yang (53QUM8BL24)` | App Store Connect calls it "Mac Installer Distribution". It signs packages, not code, so `security find-identity` lists it only with `-p basic`, never with `-p codesigning`. Expires 2027-12-27 |
| Local sandbox testing | `Developer ID Application: Chao Yang (53QUM8BL24)` | Already present |

The sandbox, App Group, and hardened-runtime entitlements are unrestricted
(Apple, "Creating distribution-signed code for the Mac"), so the app can be
signed without a profile for the store. TestFlight is stricter: it wants a
profile in the main bundle (altool 90889, "Cannot be used with TestFlight
because the bundle is missing a provisioning profile"), so the build embeds
one.

### Provisioning profile

Created on 2026-12-27 through the API and saved as
`~/.netisland/netisland-appstore.provisionprofile` (mode 0600, never in the
repository): a Mac App Store profile named "NetIsland App Store" for
`com.nux.netisland`, bound to the Apple Distribution certificate. It holds
only the application identifier, the team identifier, and the keychain
group; the sandbox entitlements are not profile entitlements. It expires on
2027-12-27 and has to be created again before then:

```sh
cert=$(tools/asc.mjs GET "/v1/certificates?filter[certificateType]=DISTRIBUTION" | jq -r '.data[0].id')
tools/asc.mjs POST /v1/profiles "{\"data\":{\"type\":\"profiles\",\"attributes\":{\"name\":\"NetIsland App Store\",\"profileType\":\"MAC_APP_STORE\"},\"relationships\":{\"bundleId\":{\"data\":{\"type\":\"bundleIds\",\"id\":\"$(cat ~/.netisland/asc-bundle-id)\"}},\"certificates\":{\"data\":[{\"type\":\"certificates\",\"id\":\"$cert\"}]}}}}" \
  | jq -r '.data.attributes.profileContent' | base64 --decode > ~/.netisland/netisland-appstore.provisionprofile
security cms -D -i ~/.netisland/netisland-appstore.provisionprofile | plutil -p -   # what it grants
```

Two more App Store rules found by validation: every file in the bundle has
to be readable by other accounts (altool 90255; a 077 umask breaks this, and
signing writes `CodeResources`, so the fix runs after the last signature),
and Xcode's `iTMSTransporter` is only a pointer to the Transporter app, so
`xcrun altool` does the validation and upload here.

What the Admin API key can and cannot do: it created the bundle ID
(`com.nux.netisland`) and both certificates. `POST /v1/apps` is refused for
it ("The resource 'apps' does not allow 'CREATE'"), so the app record and
the trader declaration are for the Account Holder in the web interface.

## Still to do in App Store Connect (the account holder)

Both are web-only for the Account Holder; the API key used here cannot do
either.

1. **Trader status under the EU Digital Services Act.** Required for every
   app, free or not. Decided on 2026-12-27: trader, with EU distribution.
   Enter the address, phone number, and email that will appear on the product
   page, then complete Apple's identity verification (Business section; allow
   a few days).
2. **The app record**: platform macOS, name NetIsland, primary language
   English (U.S.), bundle ID `com.nux.netisland` (already registered), SKU
   `netisland-mac`, category Utilities. Access: public.
3. **Metadata**: description, subtitle (≤ 30), keywords (≤ 100 bytes),
   promotional text (≤ 170), at least one 16:10 screenshot (1280×800,
   1440×900, 2560×1600, or 2880×1800, no alpha), in English and Chinese.
4. **Questionnaires**: app privacy (no data collected; the app asks for
   Location permission but never reads the location — decide before the next
   upload whether the label must say so), age rating, export compliance
   (`ITSAppUsesNonExemptEncryption` is already `false` in `Info.plist.in`).
5. **Notes for Review** (guideline 2.3.1(a)): the Live Activity capsule in
   the menu bar and the panel under it, the optional Location prompt used
   only to show the Wi-Fi network name, the optional HTTPS endpoint the user
   types in, and that the store build omits the per-app traffic breakdown
   because of the sandbox.
6. **TestFlight first**: internal testers need no Beta review; the first
   external build goes through Beta App Review. Builds expire after 90 days.

The live TestFlight state (created 2026-12-27 with `tools/asc.mjs`, the API
key in `~/.netisland`): app id `6852593112`; build `0.6` uploaded with
`altool --upload-app` (id `e5977cf1-fe79-4a36-971b-4220eca7e8f1`,
processing `VALID`); internal beta group "Internal"
(`21d50e69-bc15-4d23-bba4-aa6b595e22cb`); the account holder added as an
internal tester (`POST /v1/betaTesters` with only a `betaGroups`
relationship — `betaTesterType` and `app` are rejected); "what to test"
set via `betaBuildLocalizations` (en-US). Internal testing needs no Beta
review, so the build is installable right away.

## Submitted for review (2026-12-27)

The user chose to skip the EU storefronts, so no trader declaration was
needed: availability was created with
`POST /v2/appAvailabilities` (note **v2**; v1 404s), enumerating **all 175
territories** as `included` entries with `${CODE}` local ids —
`available: true` for 23 (Americas, developed Asia-Pacific, ARE, SAU),
`false` for every European storefront and China (no ICP filing), and
`availableInNewTerritories: false`.

Everything else went through the API (`tools/asc.mjs`, paths may now be
`/v2/...`):

- The web-created app record ships with an auto 1.0 version in
  `PREPARE_FOR_SUBMISSION`; **rename it** (`PATCH appStoreVersions`) —
  creating a second version 409s with "cannot create a new version".
- `appStoreVersionLocalizations` and `appScreenshotSets` must be created
  from their **top-level** endpoints with the parent relationship; the
  nested `/appStoreVersionLocalizations/{id}/...` paths return 405. An
  en-US localization already exists on the version — PATCH it, don't POST.
- Screenshots: reserve (`POST /v1/appScreenshots`) → upload chunks to the
  returned `uploadOperations` URLs → commit (`PATCH` with
  `uploaded: true` + MD5-base64 `sourceFileChecksum`).
- Age rating lives on `ageRatingDeclarations/{appInfo id}`; in this API
  version **`socialMedia` is a BOOLEAN**, not a "NONE" string.
- `contentRightsDeclaration` values are `DOES_NOT_USE_THIRD_PARTY_CONTENT`
  / `USES_THIRD_PARTY_CONTENT` (no OTHER variant).
- Free pricing = `POST /v1/appPriceSchedules` with baseTerritory USA and
  the `$0` `appPricePoints` id (`GET /v1/apps/{id}/appPricePoints`).
- Submission: `POST /v1/reviewSubmissions` (app only) → add the version
  via `POST /v1/reviewSubmissionItems` → `PATCH reviewSubmissions` with
  `submitted: true`. `appStoreVersionForReview` itself cannot be created,
  updated, or deleted — the item is what counts.
- **App Privacy ("data usages") has no API at all** (confirmed: the
  resource type does not exist in v1); it is the one web-only step.
- ASC error responses come in two shapes — a JSON object with `errors`, or
  a bare JSON **array** of errors after a plain-text status line. Any
  parser that only looks for an `errors` key will silently treat array
  errors as success (this produced three false "OK"s during the run).

Version 0.6 entered `WAITING_FOR_REVIEW` on 2026-12-27; its listing changed
on 2026-12-30 (next section).

## The store listing (2026-12-30)

The listing is code. `tools/store_listing.json` holds the name, subtitle,
promotional text, What's New, keywords and description of both locales, so a
change to the copy is a pull request; `tools/make_store_shots.mjs` renders the three
screenshots per locale (2880×1800, no alpha; headless Chrome over CDP, no
dependencies) and `tools/push_store_listing.mjs` pushes both:

```sh
node tools/make_store_shots.mjs               # .release/store/shots/<locale>/
open .release/store/shots                     # look at them before pushing
node tools/push_store_listing.mjs --dry-run   # the lengths, the version it would write to
node tools/push_store_listing.mjs             # the copy, then the screenshots
```

The captures show only what the sandboxed edition has — no Apps, Domains
or Protocols tabs, no RTT; the panel's Route band is left out — with RFC
5737 / 3849 addresses and a placeholder Wi-Fi name and region.

The words follow Apple's. "Dynamic Island" is the hardware (MacBook Pro
with the PROLED XDR display) and "Live Activities" the system feature, which
appear in the island there and in the menu bar on every other Mac (Apple
Support 120684, Tech Talk 111467): the name carries one, the subtitle the
other, and the description opens with both. Name "NetIsland: Network Speed"
/ "NetIsland - 灵动岛网速", subtitle "Dynamic Island Live Activities" /
"原生实时活动 · 菜单栏胶囊与流量".

Measured against App Store Connect on 2026-12-30, while version 0.6 was
`WAITING_FOR_REVIEW`:

- The limits: 30 characters for the name and the subtitle, 170 for the
  promotional text, 4000 for the description and for What's New, and 100
  **bytes** for keywords (a Chinese character is three). The pusher checks
  the copy before it touches the API.
- The copy took a PATCH in that state; a screenshot did not (`409 Can't
  Create Screenshot while Waiting For Review`). Withdrawn with `PATCH
  reviewSubmissions/{id}` and `{"canceled": true}` — removing the item is
  refused (`Cannot remove item because of state of reviewSubmission`) — the
  version became `DEVELOPER_REJECTED` with its build still attached. After
  the push it went back with the submission flow above.
- What's New took no PATCH in that state either (`Attribute 'whatsNew' cannot
  be edited at this time`), so version 0.6's zh-Hans What's New still carries
  its first draft; the field is not shown for a first version (App Store
  Connect Help, "Platform version information") and the file holds the text
  for the next one. The pusher keeps going past a refused field and names it
  at the end.
- `appScreenshotSets` takes no update (CREATE, DELETE and GET_INSTANCE
  only); the order is written through `PATCH
  appScreenshotSets/{id}/relationships/appScreenshots`.
- A chunk's headers arrive as name/value pairs (`headers`), not an object. A
  reservation that does not finish stays in the set as `AWAITING_UPLOAD`;
  the pusher deletes it, and skips a file whose name and MD5 match a finished
  screenshot, so it can be re-run.

## Sources

Apple, verified on 2026-12-26/27: App Sandbox and entitlements
(developer.apple.com/documentation/security/app-sandbox), entitlements for
network client and user-selected files, privacy manifests and required-reason
reason codes (TN3183), "Creating distribution-signed code for the Mac" and
"Packaging Mac software for distribution" (`productbuild` with
`3rd Party Mac Developer Installer`), App Store Connect Help on agreements
(a free app needs no Paid Apps Agreement, banking, or tax), TestFlight, and
the EU DSA trader requirement (developer.apple.com/support/upcoming-requirements/requirement-20250217a).


## Capsule-only submission (2026-12-29)

Version 0.6 was rejected on 2026-12-29 with an automated questionnaire:
"An automated analysis indicates the app contains VPN functionality" and
three questions (what user information is collected using VPN, for what
purposes, whether it is shared). No guideline number was given. Facts
checked on this Mac before answering: the app does not link
NetworkExtension and carries no VPN entitlement, so it cannot implement a
VPN; it only reads the system's interface list (as `ifconfig` does), and
the utun tunnels a person set up with other software appear there as
interfaces the app displays.

Decision (the developer, 2026-12-29): submit the capsule-only build,
reply to Apple that NetIsland only views the system's VPN status and
has no VPN capability, and keep the description's VPN wording — features
stated positively, nothing removed. The plan named 0.7; the listing that
went back is version 0.6 with build 0.6.1, matching the GitHub release.

### The reply, to paste into Resolution Center for the capsule-only submission

> NetIsland has no VPN capability and cannot act as a VPN: it does not
> link the NetworkExtension framework and carries no VPN entitlement
> (com.apple.developer.networkextension is absent), which an App Store
> app would require to implement one. The app only reads the system's
> list of network interfaces — the same information `ifconfig` shows —
> and displays their status. Where the person has set up a VPN with
> other software, those tunnels (utun interfaces) appear in that list,
> and the app shows their names, addresses and speeds. The app creates
> no tunnel, routes no traffic, collects no information through a VPN,
> and shares nothing with third parties; nothing leaves the device
> except optional, person-enabled public-IP and region lookups made
> directly to the endpoint the person chose. The word "VPN" in the
> description states exactly this read-only view.

The same two sentences go into App Review Information > Notes:

> NetIsland has no VPN capability: no NetworkExtension, no VPN
> entitlement, no tunnel. It only displays the system's existing network
> interfaces; interfaces shown as "VPN" belong to VPNs the person set up
> with other software. No data leaves the device except optional,
> person-enabled public-IP/region lookups.

### The listing for the capsule-only build

The description, promotional text, keywords, names and screenshots are in
the repository (The store listing, above) and were pushed on 2026-12-30.
The VPN wording stays, as decided: features stated positively, nothing
removed, and the "vpn" keyword with them. The capsule-only build went back
as version 0.6 with build 0.6.1 on 2026-12-29 — a build 0.7 was uploaded
as well and is unused — so that is the version carrying the listing.

### Checklist for the capsule-only submission

1. Merge the capsule-only pull request into main (branch
   `feat/dynamic-island-only`, PR #9). Done.
2. `NI_APP_DIR=<dir> VERSION=0.6.1 BUILD=0.6.1 tools/build_store.sh`, then
   `NI_SANDBOX=1 NI_APP=<dir>/NetIsland.app tools/selftest.sh`.
3. Upload the pkg (the doc's Uploading section). The App Store version
   carrying the listing is 0.6 with build 0.6.1; a build numbered 0.7 was
   uploaded as well and is unused.
4. Web only (the API key cannot): App Privacy — declare the Location
   permission the entitlement asks for; paste the reply above into
   Resolution Center; paste the note into App Review Information > Notes.
5. Old surfaces are gone from the app: every screenshot, the
   description and the promo must describe only what the capsule-only
   build does. `tools/store_listing.json` and `tools/make_store_shots.mjs`
   hold them (pushed 2026-12-30).
