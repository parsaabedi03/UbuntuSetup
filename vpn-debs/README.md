# VPN installer bundles

The setup reads the three bundle directories in the order specified by `packages/vpn.txt`. Each bundle uses unmodified DEB installers and a SHA-256 manifest. The package license and attribution material is included in the upstream DEBs.

- [Cloudflare WARP Linux repository](https://pkg.cloudflareclient.com/)
- [Windscribe Desktop App v2.26.9 binaries and source](https://github.com/Windscribe/Desktop-App/releases/tag/v2.26.9)
- [Proton VPN Linux repository](https://repo.protonvpn.com/debian/) and [Linux application source](https://github.com/ProtonVPN/proton-vpn-gtk-app)

Ubuntu dependencies live under `dependencies/<codename>/`. Bundles are selected using the official Ubuntu Desktop amd64 package manifests and signed APT indexes for the target release. This is dependency resolution against the Desktop package baseline. The packages and installer have not been exercised on a fresh Desktop installation.
