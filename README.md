# Sylin Package Archive

Signed native Linux repositories for **Koi** and **S²** (`koi`, `koi-k8s`, `s2`), built directly from verified GitHub Release binaries and served as static files over HTTPS.

Base URL: `https://sylin-org.github.io/packages`

---

## Debian / Ubuntu / Pop!_OS (`amd64`, `arm64`, `i386`)

```bash
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://sylin-org.github.io/packages/keys/sylin-archive-keyring.asc \
  | sudo tee /etc/apt/keyrings/sylin.asc >/dev/null
sudo chmod 0644 /etc/apt/keyrings/sylin.asc

sudo tee /etc/apt/sources.list.d/sylin.sources >/dev/null <<'EOF'
Types: deb
URIs: https://sylin-org.github.io/packages/apt
Suites: stable
Components: main
Signed-By: /etc/apt/keyrings/sylin.asc
EOF

sudo apt update
sudo apt install koi s2
```

Upgrades afterward happen through ordinary `sudo apt update && sudo apt upgrade` (or `unattended-upgrades`).

---

## Fedora / RHEL / Alma / Bluefin (`x86_64`, `aarch64`)

```bash
sudo tee /etc/yum.repos.d/sylin.repo >/dev/null <<'EOF'
[sylin]
name=Sylin Package Archive
baseurl=https://sylin-org.github.io/packages/rpm/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://sylin-org.github.io/packages/keys/sylin-archive-keyring.asc
EOF

# Standard Fedora / RHEL:
sudo dnf install koi s2
# Immutable Fedora / Bluefin (rpm-ostree):
rpm-ostree install koi s2
```

---

## Alpine Linux (`x86_64`, `aarch64`, `x86`)

```sh
sudo wget -O /etc/apk/keys/sylin@sylin.org.rsa.pub \
  https://sylin-org.github.io/packages/keys/sylin@sylin.org.rsa.pub
echo "@sylin https://sylin-org.github.io/packages/alpine/v3" | sudo tee -a /etc/apk/repositories
sudo apk update
sudo apk add koi@sylin s2@sylin
```

The `@sylin` tag selects the Sylin packages even when another repository offers the same name. On aarch64, install only `koi@sylin`.

---

## Void Linux (`x86_64`, `aarch64`, `i686`, `musl`)

```sh
# glibc Void:
echo "repository=https://sylin-org.github.io/packages/void/current" \
  | sudo tee /etc/xbps.d/99-sylin.conf
# musl Void:
# echo "repository=https://sylin-org.github.io/packages/void/current/musl" \
#   | sudo tee /etc/xbps.d/99-sylin.conf

sudo xbps-install -Sy koi s2
```

---

## Service Management

Installing a package places binaries in `/usr/bin/{koi,koi-k8s,s2}`. To register or update native machine services:

```bash
sudo koi install --machine --apply
sudo s2 install --machine --apply
```

Subsequent package upgrades (`apt upgrade`, `dnf upgrade`, `apk upgrade`, `xbps-install -Su`) atomically replace `/usr/bin/{koi,s2}` and restart already-active native services without altering `/var/lib/{koi,s2}`, CertMesh identity, or policies.

---

## Signing Keys

- **APT / RPM GPG key:** [`keys/sylin-archive-keyring.asc`](keys/sylin-archive-keyring.asc) (`27EACC98003DC087C8A100B3820CC8468282C9F7`)
- **Alpine APK RSA key:** [`keys/sylin@sylin.org.rsa.pub`](keys/sylin@sylin.org.rsa.pub)
- **Void XBPS RSA key:** [`keys/sylin-void.pub`](keys/sylin-void.pub)
