# Contributing

Contributions are welcome: bug reports, mice and apps that behave differently from Windows, and
code.

## Before changing behavior

- Read the relevant source and research in `docs/research`.
- Keep changes compatible with macOS 14 and use only the Apple frameworks already used by the app.
- Keep HID changes scoped to external mouse services. Do not change system preferences or touch
  trackpads.
- Every behavior constant must have evidence in `docs/research`. Update that evidence with the
  code when a constant changes.

## Build and self-test

Release builds use Xcode 27.3. For local builds, use Xcode or the Xcode Command Line Tools:

```sh
./build.sh selftest
./build.sh
```

The first command compiles and runs the pointer and scroll reference-vector checks on the host architecture. The second also
builds a universal `build/WinMouse.app` for Apple Silicon and Intel. For changes to the math, add or
update a focused test in `Sources/SelfTest`.

## License of contributions

By sending a pull request you agree to license your change under GPL-3.0-or-later with the terms in
[NOTICE](NOTICE). Start each new Swift file with the same three license lines as the others.

## Pull requests

Explain the user-visible change, relevant evidence, and checks you ran. Mark hardware-dependent
results as unverified unless you tested them with a physical mouse. Do not claim a release or
hardware validation that has not happened.
