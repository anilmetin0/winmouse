# Releasing

Releases are made from version tags. For a `vX.Y.Z` tag, the `Build and release` workflow runs the
self-tests, builds the universal app, signs it with the Developer ID, packs it into
`WinMouse-X.Y.Z.dmg`, has Apple notarize the image, staples the ticket, and publishes a GitHub
release whose notes are the `X.Y.Z` section of `CHANGELOG.md`. Versions with a suffix such as
`-beta.1` are marked as prereleases and do not become the latest release.

Stable releases also include `update.json`, generated from the stapled disk image. Native checks
use `/releases/latest/download/update.json`. It is uploaded after the cask has been pinned, so
the native Homebrew route sees the corresponding cask version.

After a stable release is published, the workflow updates `Casks/winmouse.rb` on `main` with
the released version and the disk image's SHA-256. The cask stays pinned to the previous stable
release until that point; never use `sha256 :no_check` for it. No separate tap repository is needed:
`brew tap anilmetin0/winmouse https://github.com/anilmetin0/winmouse` uses this repository.
Homebrew 7 and later also require `brew trust anilmetin0/winmouse`.
The contents API write uses the checked-out blob SHA, so a concurrent cask edit is rejected.

## Before tagging

1. Set `CFBundleShortVersionString` in `Resources/Info.plist` to `X.Y.Z` and raise
   `CFBundleVersion` by one. The workflow stops if the tag and the app version differ.
2. In `CHANGELOG.md`, rename `Unreleased` to `[X.Y.Z] - YYYY-MM-DD`, add a new empty
   `Unreleased` above it, and update the comparison links at the bottom.
3. Run `./build.sh dmg`, open the disk image and try the app. This needs no secrets; the result is
   signed ad hoc.
4. Complete the physical-mouse checks in [`testing.md`](testing.md), or say in the changelog which
   ones were not run.
5. Commit as `Release X.Y.Z` and make sure CI on `main` is green.

Also run `python3 scripts/test-update-cask.py`, `brew style Casks/winmouse.rb`,
`actionlint .github/workflows/release.yml` and `shellcheck build.sh scripts/setup-signing.sh`.
The workflow runs the first two on macOS.
Update both languages on the `landing` branch when installation instructions change. Its
download links and version labels follow `/releases/latest`, matching the stable Homebrew cask.

## Publish

```sh
git tag -a vX.Y.Z -m "WinMouse X.Y.Z"
git push origin vX.Y.Z
```

## Signing and notarization

Only the workflow's `package` job, on a `v*` tag, uses secrets. Pull requests, pushes to `main`, local
builds and the job that publishes the release need none. If one is missing, the tag's run stops before
anything is published. They belong to the GitHub environment `release`, which only `v*` tags can use:

| Secret | What it is |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | the Developer ID Application certificate, its key and Apple's intermediate certificate |
| `DEVELOPER_ID_PASSWORD` | the password of that file, made up by the script |
| `NOTARY_KEY_BASE64` | an individual App Store Connect API key (`.p8`), for `notarytool` |
| `NOTARY_KEY_ID` | its ID |

Set them once, and again after renewing the certificate or the key. The script checks the files, creates
the environment and prints no secret:

```sh
scripts/setup-signing.sh <private-key.pem> <developer-id.cer> <AuthKey_ID.p8>
```

A team API key also needs an issuer ID, which the script and the workflow do not pass; use an individual key.

To make the notarized image by hand, name the certificate by its SHA-1, because a keychain can hold
certificates of several teams (`security find-identity -v -p codesigning` lists them):

```sh
CODESIGN_IDENTITY=<SHA-1> NOTARY_KEY=<AuthKey_ID.p8> NOTARY_KEY_ID=<ID> ./build.sh dmg
```

"A timestamp was expected but was not found" means that a system proxy is altering Apple's timestamp
replies; turn it off while signing.

With `NOTARY_KEY` set, the build stops if the app is not signed by team 4FHPU4QAXA. If Apple refuses the
image, its log is in the output. The app needs no entitlements under the hardened runtime.

An installed copy signed by the team only accepts updates signed by the team, so never publish an
ad-hoc build after the first signed one. Copies up to 0.3.3 are signed ad hoc and accept the signed
build. Their users give WinMouse its permission one last time, since the signature changes; later
updates keep the same signing identity.

For the first signed release, also remove the "not notarized" and "Open Anyway" texts from
`README.md`, `Casks/winmouse.rb` and the landing pages.

## Check after publishing

- Download the DMG and run `xcrun stapler validate` and
  `spctl --assess --type open --context context:primary-signature -v` on it; the source must be
  `Notarized Developer ID`.
- Verify the DMG, checksum and update manifest on the GitHub release and their SHA-256, and confirm the cask's version
  and checksum match the released disk image.
- Confirm the cask update commit reached `main`, and test its download without installing
  over a developer's working copy.
- Check the English and Turkish landing pages at desktop and phone widths, including the
  install/update copy buttons and the release-notes link.
- If requesting confirmation of an issue fix, link the specific release and leave the issue
  open until the reporter confirms the result. Distinguish synthetic tests from hardware checks.
