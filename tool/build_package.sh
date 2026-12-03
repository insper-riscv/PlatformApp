#!/usr/bin/env bash
# Compila e empacota o app em dist/: um tar.gz e, com o dpkg-deb, um .deb.
set -euo pipefail
app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${app_root}"
flutter="${FLUTTER:-flutter}"
id=br.insper.riscv.PlatformApp
version="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)"
case "$(uname -m)" in
x86_64) arch=x64 deb_arch=amd64 ;;
aarch64) arch=arm64 deb_arch=arm64 ;;
*)
    echo "Arquitetura sem suporte: $(uname -m)" >&2
    exit 2
    ;;
esac

"${flutter}" pub get
"${flutter}" build linux --release
bundle="build/linux/${arch}/release/bundle"

name="platformapp-${version}-linux-${arch}"
dist="${app_root}/dist"
work="$(mktemp -d)"
trap 'rm -rf -- "${work}"' EXIT
chmod 755 "${work}"
mkdir -p "${dist}"

package="${work}/${name}"
mkdir -p "${package}/app"
cp -a "${bundle}/." "${package}/app/"
cp LICENSE "linux/packaging/${id}.desktop" "linux/packaging/${id}.svg" "${package}/"
install -m 755 linux/packaging/install.sh linux/packaging/uninstall.sh "${package}/"
tar -C "${work}" --owner=0 --group=0 -czf "${dist}/${name}.tar.gz" "${name}"
built=("${name}.tar.gz")

if command -v dpkg-deb >/dev/null; then
    root="${work}/deb"
    mkdir -p "${root}/DEBIAN" "${root}/opt/platformapp" "${root}/usr/bin" \
        "${root}/usr/share/applications" "${root}/usr/share/icons/hicolor/scalable/apps" \
        "${root}/usr/share/doc/platformapp"
    cp -a "${bundle}/." "${root}/opt/platformapp/"
    ln -s /opt/platformapp/platformapp "${root}/usr/bin/platformapp"
    cp "linux/packaging/${id}.desktop" "${root}/usr/share/applications/"
    cp "linux/packaging/${id}.svg" "${root}/usr/share/icons/hicolor/scalable/apps/"
    cp LICENSE "${root}/usr/share/doc/platformapp/copyright"
    chmod -R u=rwX,go=rX "${root}"
    cat >"${root}/DEBIAN/control" <<CONTROL
Package: platformapp
Version: ${version}
Section: devel
Priority: optional
Architecture: ${deb_arch}
Depends: libc6 (>= 2.34), libgtk-3-0 | libgtk-3-0t64, libstdc++6
Recommends: docker.io | docker-ce
Maintainer: Insper-RISC-V <https://github.com/insper-riscv/PlatformApp>
Description: Cria e edita projetos Insper-RISC-V
 Aplicativo de desktop que roda o riscv-tools na imagem Docker dev_tools.
CONTROL
    deb="platformapp_${version}_${deb_arch}.deb"
    dpkg-deb --root-owner-group --build "${root}" "${dist}/${deb}" >/dev/null
    built+=("${deb}")
fi

(cd "${dist}" && sha256sum "${built[@]}" >SHA256SUMS)
printf 'dist/%s\n' "${built[@]}" SHA256SUMS
