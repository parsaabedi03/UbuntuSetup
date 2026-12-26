# VPN installer bundles

The setup reads the three bundle directories in the order specified by `packages/vpn.txt`. Each bundle uses unmodified DEB installers and a SHA-256 manifest. The package license and attribution material is included in the upstream DEBs.

- [Cloudflare WARP Linux repository](https://pkg.cloudflareclient.com/)
- [Windscribe Desktop App v2.26.9 binaries and source](https://github.com/Windscribe/Desktop-App/releases/tag/v2.26.9)
- [Proton VPN Linux repository](https://repo.protonvpn.com/debian/) and [Linux application source](https://github.com/ProtonVPN/proton-vpn-gtk-app)

Ubuntu dependencies live under `dependencies/<codename>/`. Bundles are selected using the official Ubuntu Desktop amd64 package manifests and signed APT indexes for the target release. This is dependency resolution against the Desktop package baseline. The packages and installer have not been exercised on a fresh Desktop installation.

## Refresh the offline bundles

On an amd64 Ubuntu system with internet access and `curl`, `jq`, `gpg`, and
`ubuntu-keyring` available, run this from the repository root as a normal user.

```bash
./refresh-vpn-bundles.sh
```

The command downloads the latest stable Windscribe DEB from its official GitHub
release. For each of Ubuntu 24.04 and 26.04, it resolves WARP, Proton VPN, and the
required Ubuntu packages against the desktop image's package baseline. APT
verifies the archive downloads using signed repository metadata, and the command
verifies Windscribe against the digest in its release metadata.

The updater downloads packages only. It uses temporary APT indexes and does not
install software or change system repositories. It replaces `vpn-debs/releases/`
only after both release bundles have been prepared. The installer prefers these
per-release bundles and can still use the original layout if no refreshed
bundle exists for the target release. An interrupted refresh can be run again.

Review the changes in `vpn-debs/releases/` before committing and pushing them.
The updater leaves Git commits and pushes to you.
