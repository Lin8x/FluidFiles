# Contributing

Thanks for helping. Issues and pull requests are welcome.

- Run `flutter analyze` and `flutter test` before sending a change; CI runs both and builds
  the Linux app.
- New or reworked screens start as a clickable mockup in `mockups/` (see
  [mockups/README.md](mockups/README.md)), approved before the real screens are built.
- Keep the phone and computer screens the same; system differences belong in
  `lib/core/platform.dart`.
- Don't weaken pairing, certificate pinning or the file checks. Security reports go to
  [SECURITY.md](SECURITY.md), not public issues.
- Use made-up names and files in tests, screenshots and mockups.
