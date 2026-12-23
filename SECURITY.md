# Security

Please report vulnerabilities privately to **lin8x.github@gmail.com** rather than in a public
issue. Include the version (Settings → About), what you found and how to reproduce it. You'll
get a reply within a week.

FluidFiles' encryption and pairing haven't had a third-party review yet; don't rely on them
as audited. What they're meant to do is described in [docs/architecture.md](docs/architecture.md).

Release files are listed in `SHA256SUMS`, signed with the FluidFiles release signing key
(`docs/release-signing-key.asc`, user ID `FluidTransfer release signing
<lin8x.github@gmail.com>`; the key was made before the app was renamed). Only trust a download whose checksum matches a signed list.
