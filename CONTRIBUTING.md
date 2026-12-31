# Contributing

Thanks for your interest in contributing to IINA!

## Before You Start

1. **Check the [issue tracker](https://github.com/iina/iina/issues)** to avoid duplicate work and get community input before coding.
2. **Open a Design Proposal issue** to discuss your idea:
   - **Required** for UI changes (e.g., sidebar items, toolbar buttons, layout).
   - **Recommended** if the change contains other interactive elements (e.g., new preferences, dialogs) or is large (spanning multiple files, affecting multiple components).
   - **Optional** for small, self-contained fixes.
   
   Please submit one design proposal for one problem. The design proposal should contain:
   - What problem does it solve.
   - How does the design work with other parts of IINA, such as different OSC layouts, full screen, music mode, etc.
   - High-level idea of how you plan to implement this.
   - A mockup, if possible.
3. **Link your design proposal** in your pull request description. PRs without one (when required) may be closed without review. It is recommended to submit a design proposal before writing code. A PR will not be reviewed until the discussion in the proposal issue is completed.

By submitting a pull request,
- You give the IINA team permission to take over and modify your code at any time,
  for the sole purpose of merging it into IINA.
- You agree that your contributions are licensed under the GPLv3 license.
  In the case of a future IINA release in the App Store,
  you agree that you will not pursue any license violations that results
  solely from the conflict between the GPLv3 license and the App Store's terms of service.

## Contribution Workflow

- Follow [README.md](README.md) to set up your environment, including [downloading the pre-compiled dylibs](README.md#using-the-pre-compiled-libraries).
- Use the [latest public version of Xcode](https://itunes.apple.com/us/app/xcode/id497799835). Around June, a branch for the next macOS version may appear, but main development stays on `develop`.
- Test thoroughly, including any features that share code with your changes.
- Rebase on top of `develop` before opening your PR to avoid merge conflicts.
- Submit separate PRs for unrelated changes.
- Only include files you intentionally changed. Watch for spurious diffs in:
  - `project.pbxproj` — may change if signed with a different developer account. Changes from adding/removing files are fine.
  - `xib` files — discard changes you didn't make.

## Localizations

We use [Crowdin](https://crowdin.com/project/iina) for localization.
You must localize any new strings, and only update strings in `Base.lproj` and `en.lproj`.
Do not include translations for languages other than English.
(New English strings on `develop` sync to Crowdin automatically, and we fetch translations before each release.)

## AI Usage

AI tools are permitted, but low-quality or pure AI-generated code will likely be rejected. If you use AI:

- You must be responsible for confirming that the code complies with IINA's GPLv3 license.
- Disclose the AI usage in the PR description.
  Failure to do while submitting obviously AI-generated code may result in your PR being closed without review.
- If possible, demonstrate your own effort. If you can ask your AI to directly generate a PR, we can do the same, and it would be pointless.
- Keep the PR description concise.
  You must understand what the AI wrote and communicate the high-level design choices effectively in human language.
  Failure to do so, including replying with AI only, will likely cause your PR to be closed directly.
- Test thoroughly and remove excessive comments.

## Design Guidelines and Code Conventions

- In general, follow the [macOS Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)
  and match built-in macOS app behavior.
- Use system controls with proper font weight, size, and color.
- Leave margins everywhere. Use animations where appropriate.
- Give users more choices when possible.
- Do not introduce new `xib` files, and avoid changing existing ones.
  Use the helpers in `UIHelper` (for creating common UI components) and
  `ConstraintsSugar.swift` (for setting up AutoLayout constraints) instead.
- Add comments only when necessary.
- In your Xcode settings, use 2-space indentation and remove trailing spaces automatically.
- No fixed style guide, but we may request changes for consistency with surrounding code.
- Do not add any tests.

## Architecture

All new code should follow these guidelines:

- Only `VideoView` and `MPVController` may call mpv APIs directly.
- `PlayerCore` encapsulates playback logic. Avoid setting options/properties directly through `MPVController`.
- Window logic belongs in `MainWindowController`:
  - `windowDidLoad()` — one-time setup.
  - `windowDidOpen()` — runs each time the window appears (e.g., resetting UI). The window may not be loaded yet.
  - `windowWillClose()` — release resources and deinitialize.
- These files are generated by `other/parse_doc.rb` and **must not** be edited directly: `MPVCommand`, `MPVOption`, `MPVProperty`.

If you think this document can be improved, please open an issue.
