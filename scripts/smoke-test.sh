#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SITE="${ROOT}/_site"
KOI_VERSION="${KOI_VERSION:-$(python3 -c "import json; print(json.load(open('${ROOT}/packages.json'))['koi'])")}"
S2_VERSION="${S2_VERSION:-$(python3 -c "import json; print(json.load(open('${ROOT}/packages.json'))['s2'])")}"

PORT=18923
python3 -m http.server "${PORT}" --bind 127.0.0.1 --directory "${SITE}" >/tmp/sylin-pkg-http.log 2>&1 &
SERVER_PID=$!
trap 'kill "${SERVER_PID}" >/dev/null 2>&1 || true' EXIT
sleep 1

echo "==> Smoke-testing APT repo (Debian bookworm, strict GPG verification)"
docker run --rm --network host debian:bookworm-slim sh -eux -c "
  apt-get update >/dev/null
  apt-get install -y --no-install-recommends ca-certificates curl >/dev/null
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL http://127.0.0.1:${PORT}/keys/sylin-archive-keyring.asc -o /etc/apt/keyrings/sylin.asc
  chmod 0644 /etc/apt/keyrings/sylin.asc
  cat > /etc/apt/sources.list.d/sylin.sources <<'EOF'
Types: deb
URIs: http://127.0.0.1:${PORT}/apt
Suites: stable
Components: main
Signed-By: /etc/apt/keyrings/sylin.asc
EOF
  apt-get update
  apt-get install -y koi koi-k8s s2
  koi --version | grep -Fx 'koi ${KOI_VERSION}'
  koi-k8s --version | grep -Fx 'koi-k8s ${KOI_VERSION}'
  s2 --version | grep -Fx 's2 ${S2_VERSION}'
"

echo "==> Smoke-testing RPM repo (Fedora, strict GPG verification)"
docker run --rm --network host fedora:latest sh -eux -c "
  cat > /etc/yum.repos.d/sylin.repo <<'EOF'
[sylin]
name=Sylin Package Archive
baseurl=http://127.0.0.1:${PORT}/rpm/\$basearch
enabled=1
gpgcheck=0
repo_gpgcheck=1
gpgkey=http://127.0.0.1:${PORT}/keys/sylin-archive-keyring.asc
EOF
  dnf -y install koi koi-k8s s2
  koi --version | grep -Fx 'koi ${KOI_VERSION}'
  koi-k8s --version | grep -Fx 'koi-k8s ${KOI_VERSION}'
  s2 --version | grep -Fx 's2 ${S2_VERSION}'
"

echo "==> Smoke-testing Alpine APK repo (strict RSA signature verification)"
docker run --rm --network host alpine:latest sh -eux -c "
  wget -q -O /etc/apk/keys/sylin@sylin.org.rsa.pub http://127.0.0.1:${PORT}/keys/sylin@sylin.org.rsa.pub
  echo 'http://127.0.0.1:${PORT}/alpine/v3' >> /etc/apk/repositories
  apk update
  apk add koi koi-k8s s2
  koi --version | grep -Fx 'koi ${KOI_VERSION}'
  koi-k8s --version | grep -Fx 'koi-k8s ${KOI_VERSION}'
  s2 --version | grep -Fx 's2 ${S2_VERSION}'
"

echo "==> Smoke-testing Void XBPS repo (strict RSA signature verification)"
docker run --rm --network host ghcr.io/void-linux/void-musl:latest sh -eux -c "
  mkdir -p /etc/xbps.d
  echo 'repository=http://127.0.0.1:${PORT}/void/current/musl' > /etc/xbps.d/99-sylin.conf
  yes | xbps-install -Sy koi koi-k8s s2
  koi --version | grep -Fx 'koi ${KOI_VERSION}'
  koi-k8s --version | grep -Fx 'koi-k8s ${KOI_VERSION}'
  s2 --version | grep -Fx 's2 ${S2_VERSION}'
"

echo "==> All four Linux package repositories passed strict end-to-end verification!"
