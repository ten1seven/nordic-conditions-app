---
name: release
description: "Cut a new release of the Nordic Conditions macOS app. Use this skill whenever the user wants to release, ship, publish, or cut a new version. Handles the full pipeline: version bump, universal build, Developer ID signing with WeatherKit, notarization, Sparkle appcast, and the GitHub release that the download page and auto-updates point at."
---

# Release Nordic Conditions

Cut a new release. The argument is the version number (e.g. `1.0.1`).

**Version argument: $ARGUMENTS**

If `$ARGUMENTS` is empty, read the current `CFBundleShortVersionString` from `Resources/Info.plist` and ask the user what version to release.

## How distribution works

- **Download page:** GitHub Pages serves `docs/` from `main` at https://ten1seven.github.io/nordic-conditions-app/. Its download button links to `releases/latest/download/NordicConditions.zip`, so it always gets the newest release with no page edit.
- **Auto-updates:** the app's Sparkle updater reads `docs/appcast.xml` (published by Pages) once a day. Each `<item>` points at that release's zip and carries its EdDSA signature. The private key is in the login keychain under the account `nordic-conditions`; the public key is `SUPublicEDKey` in `Resources/Info.plist`.
- **WeatherKit:** a build only has Apple Weather if `Resources/embedded.provisionprofile` (gitignored) exists. The script refuses to release without it.

## How this works

The mechanical, failure-prone half lives in **`scripts/release.sh`**, one `set -euo pipefail` script:

> preflight → test → version bump + commit → universal build + sign (scripts/build-app.sh) → zip → notarize → staple → re-zip → verify (Gatekeeper) → Sparkle-sign

It stops at the first failure. Your job is the judgment half: release notes, the appcast entry, and the GitHub release. Don't hand-run `codesign`, `ditto`, `notarytool` or `sign_update`; run the script.

## Process

### 1. Run the build

```bash
./scripts/release.sh VERSION
```

Takes a few minutes (notarization alone is 1–3). Use a generous timeout (600000 ms). On success it prints:

```
━━ Build ready ━━
  version   1.0.1  (build 2)
  zip       /path/to/build/NordicConditions.zip
  appcast   sparkle:edSignature="..." length="..."
```

Capture the version, build number, zip path, edSignature and length.

If it exits non-zero, stop and report the error. Cases it explains itself:

- **Dirty working tree:** commit or stash first.
- **Tests failed:** fix them.
- **Notarization 403 / "required agreement is missing or has expired":** an account block. The user signs in at developer.apple.com/account, accepts the pending agreement, waits a few minutes, and re-runs.
- **Missing provisioning profile:** see README → Weather and WeatherKit.

Re-running after a failure is safe: the bump is idempotent, and `--skip-tests` skips a suite already known to pass.

### 2. Write release notes

```bash
git log $(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD)..HEAD --oneline
```

Group the changes people will notice; skip version bumps, skill and doc edits, and refactors with no visible effect. Write for a skier using the app: lead with what changed for them. Match the voice of the existing `docs/appcast.xml` entries.

### 3. Update the appcast

Add a new `<item>` at the **top** of the `<channel>` in `docs/appcast.xml`, right after the `<title>`:

```xml
    <item>
      <title>Version X.Y.Z</title>
      <sparkle:version>BUILD</sparkle:version>
      <sparkle:shortVersionString>X.Y.Z</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <pubDate>RFC 822 date, e.g. Fri, 04 Dec 2026 14:00:00 -0700</pubDate>
      <description><![CDATA[
        <ul>
          <li><strong>Headline.</strong> What changed and why it matters.</li>
        </ul>
      ]]></description>
      <enclosure
        url="https://github.com/ten1seven/nordic-conditions-app/releases/download/vX.Y.Z/NordicConditions.zip"
        sparkle:edSignature="..."
        length="..."
        type="application/octet-stream"/>
    </item>
```

The `edSignature` and `length` **must** match the zip you upload, or Sparkle rejects the update.

```bash
git add docs/appcast.xml
git commit -m "Update appcast for vX.Y.Z"
```

### 4. Push, tag and release

The zip has to exist before any app reads the new appcast, so create the release first, then push `main`:

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
gh release create vX.Y.Z build/NordicConditions.zip --title "vX.Y.Z" --notes "RELEASE_NOTES" --verify-tag
git push origin main
```

Format the GitHub notes with markdown headers and bullets, without any attribution line.

Pushing `main` redeploys Pages with the new appcast (a minute or two).

### 5. Report

Give the user the release URL and the download page URL. Notarization and Gatekeeper were already checked by the script.

## Reminders

- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; use a HEREDOC to keep the formatting.
- `scripts/release.sh --dry-run` exercises build, sign, zip and Sparkle-sign with no git writes and no notarization. Use it to check changes to the script.
