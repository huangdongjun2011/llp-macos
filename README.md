# llp-macos
The llp project for macos.

## Release signing

The `sign` GitHub Actions workflow runs on a self-hosted macOS ARM64 runner and
uses the runner user's Keychain directly. Install the Developer ID Application
certificate together with its private key in that user's Keychain before
running the workflow. The workflow verifies that the configured identity is a
usable codesigning identity and that its name matches
`APPLE_DEVELOPER_ID_APPLICATION_IDENTITY`; it does not import a `.p12` file or
create a temporary Keychain.

Keep `APPLE_DEVELOPER_ID_APPLICATION_IDENTITY`, `APPLE_TEAM_ID`, and any
`APPLE_SIGNING_ENTITLEMENTS_BASE64` value in GitHub Actions secrets. The
certificate and private key stay installed on the self-hosted runner and are
not passed through workflow secrets.
