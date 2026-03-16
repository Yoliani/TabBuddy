# Release Process

## Prerequisites

- Xcode with a valid **Developer ID Application** certificate
- Sparkle private key in your macOS Keychain (already generated — do not regenerate)
- `xcpretty` installed: `gem install xcpretty` (optional, for cleaner output)

---

## Steps

### 1. Bump the version

In Xcode, update both values in the **TabBuddy** target build settings:

| Key | Example |
|-----|---------|
| `MARKETING_VERSION` | `0.0.8` |
| `CURRENT_PROJECT_VERSION` | `9` (increment by 1) |

Commit the change:

```bash
git add TabBuddy.xcodeproj/project.pbxproj
git commit -m "feat: bump version to 0.0.8"
```

---

### 2. Build and sign the release

```bash
./scripts/release.sh 0.0.8
```

The script will:
- Archive the app in Release configuration
- Export the `.app` bundle
- Create `dist/0.0.8/TabBuddy.zip`
- Call Sparkle's `sign_update` and print the **edSignature**

Copy both the **edSignature** and the **zip size in bytes** from the output.

---

### 3. Update `appcast.xml`

Add a new `<item>` block at the top of the channel (above the previous release):

```xml
<item>
    <title>Version 0.0.8</title>
    <pubDate>Fri, 06 Mar 2026 00:00:00 +0000</pubDate>
    <sparkle:version>9</sparkle:version>
    <sparkle:shortVersionString>0.0.8</sparkle:shortVersionString>
    <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
    <description><![CDATA[
        <h3>What's New in 0.0.8</h3>
        <ul>
            <li>Your changes here</li>
        </ul>
    ]]></description>
    <enclosure
        url="https://github.com/OWNER/TabBuddy/releases/download/v0.0.8/TabBuddy.zip"
        sparkle:edSignature="PASTE_SIGNATURE_HERE"
        length="PASTE_BYTE_LENGTH_HERE"
        type="application/octet-stream"
    />
</item>
```

---

### 4. Commit and push `appcast.xml`

```bash
git add appcast.xml
git commit -m "release: v0.0.8"
git push origin main
```

> Sparkle fetches the appcast from `main` — it must be pushed **before** publishing the GitHub release.

---

### 5. Create the GitHub Release

```bash
gh release create v0.0.8 dist/0.0.8/TabBuddy.zip \
    --title "v0.0.8" \
    --notes "Release notes here."
```

Or create it manually at `https://github.com/OWNER/TabBuddy/releases/new`.

---

## Sparkle key reference

| Item | Location |
|------|----------|
| Private key | macOS Keychain (never committed) |
| Public key | `SPARKLE_PUBLIC_ED_KEY` in `project.pbxproj` |
| Feed URL | `SPARKLE_FEED_URL` in `project.pbxproj` → `appcast.xml` on `main` |
| Sign tool | `sign_update` inside Xcode DerivedData (built with the project) |

> If you switch machines, export the Sparkle private key from Keychain Access and import it on the new machine before signing releases.
