#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${ROOT}/_work"
SITE="${ROOT}/_site"
KEYS_DIR="${ROOT}/keys"
PRIV_DIR="${SYLIN_PRIV_DIR:?SYLIN_PRIV_DIR must point to a 0700 directory containing signing keys}"

KOI_VERSION="${KOI_VERSION:-$(python3 -c "import json; print(json.load(open('${ROOT}/packages.json'))['koi'])")}"
S2_VERSION="${S2_VERSION:-$(python3 -c "import json; print(json.load(open('${ROOT}/packages.json'))['s2'])")}"
SITE_URL="${SITE_URL:-https://sylin-org.github.io/packages}"

echo "==> Building Sylin package repositories for koi=${KOI_VERSION}, s2=${S2_VERSION}"

rm -rf "${WORK}" "${SITE}"
mkdir -p "${WORK}/dl/koi" "${WORK}/dl/s2" "${WORK}/bin" \
  "${SITE}/keys" \
  "${SITE}/apt/pool/main/k/koi" \
  "${SITE}/apt/pool/main/s/s2" \
  "${SITE}/rpm/x86_64" \
  "${SITE}/rpm/aarch64" \
  "${SITE}/alpine/v3/x86_64" \
  "${SITE}/alpine/v3/aarch64" \
  "${SITE}/alpine/v3/x86" \
  "${SITE}/void/current" \
  "${SITE}/void/current/musl"

cp -a "${KEYS_DIR}/"* "${SITE}/keys/"

# ---------------------------------------------------------------------------
# 1. Download and fail-closed SHA-256 verify GitHub Release binaries
# ---------------------------------------------------------------------------
download_verified() {
  local base_url="$1"
  local checksums_file="$2"
  local out_dir="$3"
  shift 3
  curl -fsSL "${base_url}/${checksums_file}" -o "${out_dir}/${checksums_file}"
  for asset in "$@"; do
    echo "  -> Fetching ${asset}"
    curl -fsSL "${base_url}/${asset}" -o "${out_dir}/${asset}"
    expected=$(awk -v f="${asset}" '$2 == f || $2 == "*"f {print $1}' "${out_dir}/${checksums_file}")
    if [[ -z "${expected}" ]]; then
      echo "ERROR: ${asset} missing from ${checksums_file}" >&2
      exit 1
    fi
    actual=$(sha256sum "${out_dir}/${asset}" | awk '{print $1}')
    if [[ "${actual}" != "${expected}" ]]; then
      echo "ERROR: SHA-256 mismatch for ${asset}: expected ${expected}, got ${actual}" >&2
      exit 1
    fi
  done
}

KOI_BASE="https://github.com/sylin-org/koi/releases/download/v${KOI_VERSION}"
download_verified "${KOI_BASE}" "CHECKSUMS.txt" "${WORK}/dl/koi" \
  "koi-${KOI_VERSION}-x86_64-unknown-linux-gnu.tar.gz" \
  "koi-${KOI_VERSION}-aarch64-unknown-linux-gnu.tar.gz" \
  "koi-${KOI_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
  "koi-${KOI_VERSION}-aarch64-unknown-linux-musl.tar.gz" \
  "koi-${KOI_VERSION}-i686-unknown-linux-musl.tar.gz"

S2_BASE="https://github.com/sylin-org/s2/releases/download/v${S2_VERSION}"
download_verified "${S2_BASE}" "SHA256SUMS.txt" "${WORK}/dl/s2" \
  "s2-linux-x86_64-musl" \
  "s2-linux-i686-musl"

# Extract Koi binaries cleanly
for target in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu x86_64-unknown-linux-musl aarch64-unknown-linux-musl i686-unknown-linux-musl; do
  mkdir -p "${WORK}/bin/koi-${target}"
  tar -xzf "${WORK}/dl/koi/koi-${KOI_VERSION}-${target}.tar.gz" -C "${WORK}/bin/koi-${target}"
  chmod 0755 "${WORK}/bin/koi-${target}/koi" "${WORK}/bin/koi-${target}/koi-k8s"
done

chmod 0755 "${WORK}/dl/s2/s2-linux-x86_64-musl" "${WORK}/dl/s2/s2-linux-i686-musl"

# ---------------------------------------------------------------------------
# 2. Package .deb, .rpm, and .apk with nfpm
# ---------------------------------------------------------------------------
export APK_KEY_PATH="${PRIV_DIR}/sylin-alpine.rsa"
chmod 0755 "${ROOT}/scripts/postinstall-koi.sh" "${ROOT}/scripts/postinstall-s2.sh"

pkg_nfpm() {
  local cfg="$1" pkg_type="$2" version="$3" arch="$4" bin="$5" out="$6"
  local rendered="${WORK}/nfpm.yaml"
  VERSION="${version}" PKG_ARCH="${arch}" BIN_PATH="${bin}" APK_KEY_PATH="${APK_KEY_PATH}" \
    python3 -c '
import os, sys
text = open(sys.argv[1]).read()
for k in ("VERSION", "PKG_ARCH", "BIN_PATH", "APK_KEY_PATH"):
    text = text.replace("${" + k + "}", os.environ[k])
open(sys.argv[2], "w").write(text)
' "${ROOT}/${cfg}" "${rendered}"
  nfpm package --config "${rendered}" --packager "${pkg_type}" --target "${out}"
}

echo "==> Building DEB packages (amd64, arm64, i386)"
pkg_nfpm nfpm/koi.yaml     deb "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-gnu/koi"      "${SITE}/apt/pool/main/k/koi/koi_${KOI_VERSION}_amd64.deb"
pkg_nfpm nfpm/koi.yaml     deb "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-gnu/koi"     "${SITE}/apt/pool/main/k/koi/koi_${KOI_VERSION}_arm64.deb"
pkg_nfpm nfpm/koi.yaml     deb "${KOI_VERSION}" 386   "${WORK}/bin/koi-i686-unknown-linux-musl/koi"       "${SITE}/apt/pool/main/k/koi/koi_${KOI_VERSION}_i386.deb"
pkg_nfpm nfpm/koi-k8s.yaml deb "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-gnu/koi-k8s"  "${SITE}/apt/pool/main/k/koi/koi-k8s_${KOI_VERSION}_amd64.deb"
pkg_nfpm nfpm/koi-k8s.yaml deb "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-gnu/koi-k8s" "${SITE}/apt/pool/main/k/koi/koi-k8s_${KOI_VERSION}_arm64.deb"
pkg_nfpm nfpm/koi-k8s.yaml deb "${KOI_VERSION}" 386   "${WORK}/bin/koi-i686-unknown-linux-musl/koi-k8s"   "${SITE}/apt/pool/main/k/koi/koi-k8s_${KOI_VERSION}_i386.deb"
pkg_nfpm nfpm/s2.yaml      deb "${S2_VERSION}"  amd64 "${WORK}/dl/s2/s2-linux-x86_64-musl"                "${SITE}/apt/pool/main/s/s2/s2_${S2_VERSION}_amd64.deb"
pkg_nfpm nfpm/s2.yaml      deb "${S2_VERSION}"  386   "${WORK}/dl/s2/s2-linux-i686-musl"                  "${SITE}/apt/pool/main/s/s2/s2_${S2_VERSION}_i386.deb"

echo "==> Building RPM packages (x86_64, aarch64)"
pkg_nfpm nfpm/koi.yaml     rpm "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-gnu/koi"      "${SITE}/rpm/x86_64/koi-${KOI_VERSION}-1.x86_64.rpm"
pkg_nfpm nfpm/koi.yaml     rpm "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-gnu/koi"     "${SITE}/rpm/aarch64/koi-${KOI_VERSION}-1.aarch64.rpm"
pkg_nfpm nfpm/koi-k8s.yaml rpm "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-gnu/koi-k8s"  "${SITE}/rpm/x86_64/koi-k8s-${KOI_VERSION}-1.x86_64.rpm"
pkg_nfpm nfpm/koi-k8s.yaml rpm "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-gnu/koi-k8s" "${SITE}/rpm/aarch64/koi-k8s-${KOI_VERSION}-1.aarch64.rpm"
pkg_nfpm nfpm/s2.yaml      rpm "${S2_VERSION}"  amd64 "${WORK}/dl/s2/s2-linux-x86_64-musl"                "${SITE}/rpm/x86_64/s2-${S2_VERSION}-1.x86_64.rpm"

echo "==> Building Alpine APK packages (x86_64, aarch64, x86)"
pkg_nfpm nfpm/koi.yaml     apk "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-musl/koi"      "${SITE}/alpine/v3/x86_64/koi-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/koi.yaml     apk "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-musl/koi"     "${SITE}/alpine/v3/aarch64/koi-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/koi.yaml     apk "${KOI_VERSION}" 386   "${WORK}/bin/koi-i686-unknown-linux-musl/koi"        "${SITE}/alpine/v3/x86/koi-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/koi-k8s.yaml apk "${KOI_VERSION}" amd64 "${WORK}/bin/koi-x86_64-unknown-linux-musl/koi-k8s"  "${SITE}/alpine/v3/x86_64/koi-k8s-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/koi-k8s.yaml apk "${KOI_VERSION}" arm64 "${WORK}/bin/koi-aarch64-unknown-linux-musl/koi-k8s" "${SITE}/alpine/v3/aarch64/koi-k8s-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/koi-k8s.yaml apk "${KOI_VERSION}" 386   "${WORK}/bin/koi-i686-unknown-linux-musl/koi-k8s"    "${SITE}/alpine/v3/x86/koi-k8s-${KOI_VERSION}-r0.apk"
pkg_nfpm nfpm/s2.yaml      apk "${S2_VERSION}"  amd64 "${WORK}/dl/s2/s2-linux-x86_64-musl"                 "${SITE}/alpine/v3/x86_64/s2-${S2_VERSION}-r0.apk"
pkg_nfpm nfpm/s2.yaml      apk "${S2_VERSION}"  386   "${WORK}/dl/s2/s2-linux-i686-musl"                   "${SITE}/alpine/v3/x86/s2-${S2_VERSION}-r0.apk"

# ---------------------------------------------------------------------------
# 3. Import GPG key and generate signed APT + RPM repositories
# ---------------------------------------------------------------------------
export GNUPGHOME="${WORK}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --import "${PRIV_DIR}/sylin-gpg-private.asc"
GPG_KEY_ID=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/{print $10; exit}')

echo "==> Generating signed APT repository"
(
  cd "${SITE}/apt"
  for arch in amd64 arm64 i386; do
    out="dists/stable/main/binary-${arch}"
    mkdir -p "${out}"
    dpkg-scanpackages --arch "${arch}" --multiversion pool/main > "${out}/Packages"
    gzip -9nc "${out}/Packages" > "${out}/Packages.gz"
  done
  cd dists/stable
  apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Sylin" \
    -o APT::FTPArchive::Release::Label="Sylin Package Archive" \
    -o APT::FTPArchive::Release::Suite="stable" \
    -o APT::FTPArchive::Release::Codename="stable" \
    -o APT::FTPArchive::Release::Architectures="amd64 arm64 i386" \
    -o APT::FTPArchive::Release::Components="main" \
    release . > Release
  gpg --batch --yes --default-key "${GPG_KEY_ID}" --digest-algo SHA256 -abs -o Release.gpg Release
  gpg --batch --yes --default-key "${GPG_KEY_ID}" --digest-algo SHA256 --clearsign -o InRelease Release
)

echo "==> Generating signed RPM repositories"
for arch in x86_64 aarch64; do
  createrepo_c "${SITE}/rpm/${arch}"
  gpg --batch --yes --default-key "${GPG_KEY_ID}" --digest-algo SHA256 --detach-sign --armor \
    -o "${SITE}/rpm/${arch}/repodata/repomd.xml.asc" \
    "${SITE}/rpm/${arch}/repodata/repomd.xml"
done

# ---------------------------------------------------------------------------
# 4. Index and sign Alpine APK repositories inside ephemeral Alpine container
# ---------------------------------------------------------------------------
echo "==> Generating signed Alpine APKINDEX.tar.gz"
docker run --rm \
  -v "${SITE}/alpine:/alpine" \
  -v "${PRIV_DIR}/sylin-alpine.rsa:/keys/sylin@sylin.org.rsa:ro" \
  -v "${KEYS_DIR}/sylin@sylin.org.rsa.pub:/etc/apk/keys/sylin@sylin.org.rsa.pub:ro" \
  alpine:latest sh -eux -c '
    apk add --no-cache abuild apk-tools >/dev/null
    for arch in x86_64 aarch64 x86; do
      dir="/alpine/v3/${arch}"
      apk index --rewrite-arch "${arch}" -o "${dir}/APKINDEX.tar.gz" "${dir}"/*.apk
      abuild-sign -k /keys/sylin@sylin.org.rsa "${dir}/APKINDEX.tar.gz"
    done
  '

# ---------------------------------------------------------------------------
# 5. Build and sign Void Linux XBPS packages & repositories
# ---------------------------------------------------------------------------
echo "==> Building signed Void Linux XBPS repositories"
docker run --rm \
  -e "KOI_VERSION=${KOI_VERSION}" \
  -e "S2_VERSION=${S2_VERSION}" \
  -v "${WORK}:/work:ro" \
  -v "${ROOT}/scripts:/scripts:ro" \
  -v "${SITE}/void:/void" \
  -v "${PRIV_DIR}/sylin-void.pem:/keys/sylin-void.pem:ro" \
  ghcr.io/void-linux/void-musl:latest sh -eux -c '
    xbps-install -Suy xbps >/dev/null 2>&1 || true
    make_xbps() {
      pkg="$1"; ver="$2"; arch="$3"; bin="$4"; desc="$5"; post="$6"; outdir="$7"
      stage="/tmp/stage-${pkg}-${arch}"
      rm -rf "$stage"
      mkdir -p "$stage/usr/bin"
      install -m 0755 "$bin" "$stage/usr/bin/$pkg"
      if [ -n "$post" ]; then
        cat > "$stage/INSTALL" <<EOF
case "\$ACTION" in
post)
$(cat "$post")
;;
esac
EOF
        chmod 0755 "$stage/INSTALL"
      fi
      (cd "$outdir" && xbps-create -A "$arch" -n "${pkg}-${ver}_1" -s "$desc" -l "Apache-2.0, MIT" -H "https://github.com/sylin-org" "$stage")
      rm -rf "$stage"
    }

    # glibc Void repos (x86_64, aarch64, i686) using static musl binaries
    make_xbps koi     "$KOI_VERSION" x86_64  /work/bin/koi-x86_64-unknown-linux-musl/koi      "Koi local discovery and CertMesh daemon"    /scripts/postinstall-koi.sh /void/current
    make_xbps koi     "$KOI_VERSION" aarch64 /work/bin/koi-aarch64-unknown-linux-musl/koi     "Koi local discovery and CertMesh daemon"    /scripts/postinstall-koi.sh /void/current
    make_xbps koi     "$KOI_VERSION" i686    /work/bin/koi-i686-unknown-linux-musl/koi        "Koi local discovery and CertMesh daemon"    /scripts/postinstall-koi.sh /void/current
    make_xbps koi-k8s "$KOI_VERSION" x86_64  /work/bin/koi-x86_64-unknown-linux-musl/koi-k8s  "Koi Kubernetes bridge controller"           ""                          /void/current
    make_xbps koi-k8s "$KOI_VERSION" aarch64 /work/bin/koi-aarch64-unknown-linux-musl/koi-k8s "Koi Kubernetes bridge controller"           ""                          /void/current
    make_xbps koi-k8s "$KOI_VERSION" i686    /work/bin/koi-i686-unknown-linux-musl/koi-k8s    "Koi Kubernetes bridge controller"           ""                          /void/current
    make_xbps s2      "$S2_VERSION"  x86_64  /work/dl/s2/s2-linux-x86_64-musl                 "S2 Semantic Substrate host daemon and CLI"  /scripts/postinstall-s2.sh  /void/current
    make_xbps s2      "$S2_VERSION"  i686    /work/dl/s2/s2-linux-i686-musl                   "S2 Semantic Substrate host daemon and CLI"  /scripts/postinstall-s2.sh  /void/current

    # musl Void repos (x86_64-musl, aarch64-musl)
    make_xbps koi     "$KOI_VERSION" x86_64-musl  /work/bin/koi-x86_64-unknown-linux-musl/koi      "Koi local discovery and CertMesh daemon"   /scripts/postinstall-koi.sh /void/current/musl
    make_xbps koi     "$KOI_VERSION" aarch64-musl /work/bin/koi-aarch64-unknown-linux-musl/koi     "Koi local discovery and CertMesh daemon"   /scripts/postinstall-koi.sh /void/current/musl
    make_xbps koi-k8s "$KOI_VERSION" x86_64-musl  /work/bin/koi-x86_64-unknown-linux-musl/koi-k8s  "Koi Kubernetes bridge controller"          ""                          /void/current/musl
    make_xbps koi-k8s "$KOI_VERSION" aarch64-musl /work/bin/koi-aarch64-unknown-linux-musl/koi-k8s "Koi Kubernetes bridge controller"          ""                          /void/current/musl
    make_xbps s2      "$S2_VERSION"  x86_64-musl  /work/dl/s2/s2-linux-x86_64-musl                 "S2 Semantic Substrate host daemon and CLI" /scripts/postinstall-s2.sh  /void/current/musl

    export XBPS_PASSPHRASE=""
    for pair in \
      "x86_64:/void/current" \
      "aarch64:/void/current" \
      "i686:/void/current" \
      "x86_64-musl:/void/current/musl" \
      "aarch64-musl:/void/current/musl"
    do
      arch="${pair%%:*}"
      repo="${pair#*:}"
      XBPS_TARGET_ARCH="$arch" xbps-rindex -a "$repo"/*."${arch}.xbps"
      XBPS_TARGET_ARCH="$arch" xbps-rindex --sign --signedby "Sylin Package Archive <packages@sylin.org>" --privkey /keys/sylin-void.pem "$repo"
      XBPS_TARGET_ARCH="$arch" xbps-rindex --sign-pkg --privkey /keys/sylin-void.pem "$repo"/*."${arch}.xbps"
    done
  '

# ---------------------------------------------------------------------------
# 6. Write static landing page
# ---------------------------------------------------------------------------
cat > "${SITE}/index.html" <<EOF
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Sylin Package Archive</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 780px; margin: 2.5rem auto; padding: 0 1rem; line-height: 1.6; color: #1f2328; }
    code, pre { background: #f6f8fa; border-radius: 6px; font-family: ui-monospace, SFMono-Regular, monospace; }
    pre { padding: 1rem; overflow-x: auto; }
    code { padding: 0.15rem 0.35rem; }
  </style>
</head>
<body>
  <h1>Sylin Package Archive</h1>
  <p>Signed native Linux repositories for <strong>Koi ${KOI_VERSION}</strong> and <strong>S&sup2; ${S2_VERSION}</strong>.</p>
  <ul>
    <li><strong>APT</strong> (Debian / Ubuntu / Pop!_OS — <code>amd64</code>, <code>arm64</code>, <code>i386</code>): <code>${SITE_URL}/apt</code></li>
    <li><strong>RPM</strong> (Fedora / RHEL / Bluefin — <code>x86_64</code>, <code>aarch64</code>): <code>${SITE_URL}/rpm/\$basearch</code></li>
    <li><strong>Alpine APK</strong> (<code>x86_64</code>, <code>aarch64</code>, <code>x86</code>): <code>${SITE_URL}/alpine/v3</code></li>
    <li><strong>Void XBPS</strong> (<code>x86_64</code>, <code>aarch64</code>, <code>i686</code>, <code>musl</code>): <code>${SITE_URL}/void/current</code></li>
    <li><strong>Signing keys</strong>: <a href="keys/sylin-archive-keyring.asc">GPG (APT/RPM)</a> &middot; <a href="keys/sylin@sylin.org.rsa.pub">Alpine RSA</a> &middot; <a href="keys/sylin-void.pub">Void RSA</a></li>
  </ul>
  <p>Full setup instructions: <a href="https://github.com/sylin-org/packages">github.com/sylin-org/packages</a></p>
</body>
</html>
EOF

echo "==> Repository build complete at ${SITE}"
