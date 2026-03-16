# Contributing to TabBuddy

Thanks for your interest in contributing! Here's everything you need to get started.

## Requirements

- macOS 26.2+
- Xcode 26+
- An Apple Developer account (free tier is fine for local builds)

## Getting Started

```bash
git clone https://github.com/Yoliani/TabBuddy.git
cd TabBuddy
open TabBuddy.xcodeproj
```

1. In Xcode, open **TabBuddy → Signing & Capabilities** and select your own Apple Developer team.
2. Change the **Bundle Identifier** to something you own (e.g. `com.yourname.TabBuddy`).
   Xcode writes your Team ID and bundle ID to `project.pbxproj` locally — **do not commit those changes**.
3. App Sandbox is already disabled — no changes needed there.
4. Build and run the `TabBuddy` scheme.

> The first time you run the app, macOS will prompt for Accessibility access. Grant it in
> **System Settings → Privacy & Security → Accessibility**.

## What to Work On

- Browse [open issues](https://github.com/Yoliani/TabBuddy/issues) for bugs and feature requests.
- For larger changes, open an issue first to discuss the approach before writing code.

## Adding a New Tab Provider

Tab providers live in `TabBuddy/TabProviders/Plugins/`. Each plugin implements the `TabProviderPlugin` protocol defined in `TabProviders/TabProviderPlugin.swift`.

1. Create a new file `TabBuddy/TabProviders/Plugins/YourAppTabPlugin.swift`.
2. Implement `TabProviderPlugin` — at minimum `appBundleIdentifiers` and `fetchTabs(for:)`.
3. Register your plugin in `TabProvider.swift` alongside the existing plugins.
4. Test it manually by running the app with the target app open.

## Pull Requests

- Keep PRs focused — one feature or fix per PR.
- Match the existing Swift style (no forced `try!`, prefer `guard` over nested `if let`, etc.).
- If your change touches the hotkey or CGEvent tap code, test with both Option+Tab and Cmd+Tab modes.
- Describe what you changed and why in the PR description.

## Sensitive Files — Do Not Commit

| File / value | Why |
|---|---|
| `DEVELOPMENT_TEAM` in `project.pbxproj` | Your personal Apple Team ID |
| `SPARKLE_PRIVATE_ED_KEY` | Sparkle signing key — lives in Keychain only |
| Any `sparkle_private_key*` file | Already in `.gitignore` |

## License

By contributing you agree that your contributions will be licensed under the [MIT License](LICENSE).
