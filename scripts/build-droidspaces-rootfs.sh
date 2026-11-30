#!/bin/bash
# Builds a DroidSpaces-ready Arch Linux ARM aarch64 rootfs from the WinHub gaming runtime
# (winhub-emu/winhub).
#
# Usage:
#   scripts/build-droidspaces-rootfs.sh <work-dir> <output.tar.xz> [--img <output.img> [size_mb]]
#
# Host requirements:
#   curl, tar, xz, ar (binutils), python3, proot, qemu-aarch64-static,
#   aarch64-linux-gnu-gcc/g++, i686-linux-gnu-gcc, x86_64-linux-gnu-gcc,
#   meson >= 1.5, ninja, glslangValidator, cmake, pkg-config, patch,
#   mke2fs (e2fsprogs, only if --img is used).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
work=${1:?work dir}
out=${2:?output .tar.xz path}
shift 2

img_out=""
img_size_mb=4096
while [ $# -gt 0 ]; do
  case "$1" in
    --img)
      img_out=${2:?missing image path after --img}
      shift 2
      if [ $# -gt 0 ] && [[ "$1" =~ ^[0-9]+$ ]]; then
        img_size_mb="$1"
        shift
      fi
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
if [ -n "$img_out" ]; then
  case "$img_out" in /*) ;; *) img_out="$PWD/$img_out" ;; esac
fi

mkdir -p "$(dirname "$out")" "$work/db" "$work/pkgs" "$work/rootfs"
cd "$work"

mirror=http://mirror.archlinuxarm.org/aarch64
base_url=http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz

# WinHub gaming stack + DroidSpaces container essentials (systemd, sudo, networking, audio)
seeds=(
  systemd systemd-sysvcompat sudo iproute2 iputils
  gamescope mesa vulkan-freedreno xorg-xwayland xorg-xhost xorg-xrandr vulkan-tools wayland-utils
  mesa-utils foot pcmanfm unzip dbus pulseaudio libpulse nss libnm curl ca-certificates
  fontconfig freetype2 bash coreutils grep sed gawk which findutils glib2 libglvnd ibus
  libxcomposite libxdamage libxrandr wayland wayland-protocols libxcb libxshmfence
  xkeyboard-config xorg-xkbcomp python libxtst libxi ttf-dejavu openal libvdpau lsof
)

echo "== [1/8] Fetching Arch Linux ARM package databases..."
for repo_name in core extra alarm; do
  [ -s "db/$repo_name.db" ] || curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors \
    -o "db/$repo_name.db" "$mirror/$repo_name/$repo_name.db"
  mkdir -p "db/x_$repo_name"
  tar -xzf "db/$repo_name.db" -C "db/x_$repo_name"
done

echo "== [2/8] Resolving package closure..."
python3 - "${seeds[@]}" > pkglist.txt <<'PY'
import os, sys, collections
pkgs, provides = {}, collections.defaultdict(list)
def strip(d):
    for op in (">=", "<=", "==", ">", "<", "="):
        if op in d: return d.split(op)[0]
    return d
for repo in ("core", "extra", "alarm"):
    base = os.path.join("db", "x_" + repo)
    for entry in os.listdir(base):
        fields, key = {}, None
        for name in ("desc", "depends"):
            path = os.path.join(base, entry, name)
            if not os.path.exists(path): continue
            for line in open(path, encoding="utf-8", errors="replace"):
                line = line.rstrip("\n")
                if line.startswith("%") and line.endswith("%"): key = line.strip("%"); fields[key] = []
                elif line == "": key = None
                elif key: fields[key].append(line)
        n = fields.get("NAME", [None])[0]
        if not n: continue
        rec = {"repo": repo, "file": fields["FILENAME"][0],
               "depends": [strip(d) for d in fields.get("DEPENDS", [])],
               "provides": [strip(p) for p in fields.get("PROVIDES", [])]}
        pkgs[n] = rec
        provides[n].append(n)
        for p in rec["provides"]: provides[p].append(n)
seen, queue, missing = set(), list(sys.argv[1:]), []
while queue:
    want = queue.pop()
    real = want if want in pkgs else (provides.get(want) or [None])[0]
    if real is None: missing.append(want); continue
    if real in seen: continue
    seen.add(real)
    queue.extend(pkgs[real]["depends"])
if missing: sys.exit("unresolved: " + " ".join(missing))
for n in sorted(seen): print(pkgs[n]["repo"] + "/" + pkgs[n]["file"])
PY
echo "Resolved $(wc -l < pkglist.txt) packages."

echo "== [3/8] Downloading Arch Linux ARM base + packages..."
while read -r entry; do
  file=${entry#*/}
  if ! tar -tf "pkgs/$file" >/dev/null 2>&1; then
    rm -f "pkgs/$file"
    curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors -o "pkgs/$file" "$mirror/$entry"
    tar -tf "pkgs/$file" >/dev/null
  fi
done < pkglist.txt

[ -s base.tar.gz ] || curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors -o base.tar.gz "$base_url"

echo "== [4/8] Extracting base rootfs + packages..."
rm -rf rootfs && mkdir rootfs
tar -xzf base.tar.gz -C rootfs --no-same-owner --no-same-permissions --exclude=dev 2>/dev/null || true
while read -r entry; do
  file=${entry#*/}
  tar -xf "pkgs/$file" -C rootfs --no-same-owner --no-same-permissions \
    --exclude=.PKGINFO --exclude=.MTREE --exclude=.INSTALL --exclude=.BUILDINFO --exclude=.CHANGELOG
done < pkglist.txt
chmod -R u+rwX rootfs

echo "== [5/8] Cross-building Mesa Turnip (KGSL backend)..."
"$here/build-turnip.sh" "$work/turnip" "$work/rootfs"
install -m 755 "$work/turnip/libvulkan_freedreno.so" rootfs/usr/lib/libvulkan_freedreno.so
mkdir -p rootfs/usr/share/vulkan/icd.d
printf '{\n    "ICD": {\n        "api_version": "1.4.0",\n        "library_path": "/usr/lib/libvulkan_freedreno.so"\n    },\n    "file_format_version": "1.0.0"\n}\n' \
  > rootfs/usr/share/vulkan/icd.d/freedreno_icd.json
rm -f rootfs/usr/share/vulkan/icd.d/nvidia_icd.json

echo "== [6/8] Installing GTK 2 & GStreamer compatibility libraries for Steam/Proton..."
gtk2_deb=libgtk2.0-0t64_2.24.33-7_arm64.deb
gtk2_sha=28b2f1622197443f07f25a93e03db1a964184946ac12f501b8221c895026d0ca
[ -s "pkgs/$gtk2_deb" ] || curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors \
  -o "pkgs/$gtk2_deb" "http://deb.debian.org/debian/pool/main/g/gtk+2.0/$gtk2_deb"
echo "$gtk2_sha  pkgs/$gtk2_deb" | sha256sum -c --quiet
rm -rf gtk2 && mkdir gtk2 && (cd gtk2 && ar x "../pkgs/$gtk2_deb" && tar -xf data.tar.*)
for n in gtk gdk; do
  install -m 755 "gtk2/usr/lib/aarch64-linux-gnu/lib$n-x11-2.0.so.0.2400.33" rootfs/usr/lib/
  ln -sfn "lib$n-x11-2.0.so.0.2400.33" "rootfs/usr/lib/lib$n-x11-2.0.so.0"
done

gst_debs="
libnettle8_3.8.1-2_arm64.deb c945ff210df69cf7b95e935b8fa936e81c1c1f475355e3d5db83510b174f0cd6 https://deb.debian.org/debian/pool/main/n/nettle/libnettle8_3.8.1-2_arm64.deb
libtheora0_1.1.1+dfsg.1-16.1build3_arm64.deb 78ebaa1c851465dac9e13532623a4e41d28ed55f3df0353daf7c29d96a2e2b87 http://ports.ubuntu.com/ubuntu-ports/pool/main/libt/libtheora/libtheora0_1.1.1+dfsg.1-16.1build3_arm64.deb
libvpx9_1.14.0-1ubuntu2_arm64.deb 809bf0d9435520793838a99072ca365ab23956def3583c3b8b4e253135d8e9f4 http://ports.ubuntu.com/ubuntu-ports/pool/main/libv/libvpx/libvpx9_1.14.0-1ubuntu2_arm64.deb
"
rm -rf gstlibs && mkdir gstlibs
while read -r deb sha url; do
  [ -n "$deb" ] || continue
  [ -s "pkgs/$deb" ] || curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors -o "pkgs/$deb" "$url"
  echo "$sha  pkgs/$deb" | sha256sum -c --quiet
  (cd gstlibs && ar x "../pkgs/$deb" && tar -xf data.tar.* && rm -f data.tar.* control.tar.* debian-binary)
done <<< "$gst_debs"
find gstlibs/usr/lib -maxdepth 2 -name '*.so.*' -type f -exec cp -a {} rootfs/usr/lib/ \;
for so in rootfs/usr/lib/libnettle.so.8.* rootfs/usr/lib/libtheoradec.so.1.* rootfs/usr/lib/libtheoraenc.so.1.* \
          rootfs/usr/lib/libtheora.so.0.* rootfs/usr/lib/libvpx.so.9.*; do
  [ -f "$so" ] || continue
  base=$(basename "$so")
  ln -sfn "$base" "rootfs/usr/lib/$(echo "$base" | sed -E 's/(\.so\.[0-9]+).*/\1/')"
done

echo "== [7/8] Building WinHub preload shims & applying DroidSpaces overlay..."
mkdir -p rootfs/usr/local/lib
aarch64-linux-gnu-gcc -shared -fPIC -O2 -Wall -pthread \
  -o rootfs/usr/local/lib/libblsysv-aarch64.so "$repo/preload/sysv.c" -ldl
aarch64-linux-gnu-gcc -shared -fPIC -O2 -Wall -pthread \
  -o rootfs/usr/local/lib/libblsession.so "$repo"/preload/*.c -ldl
for guest in i686 x86_64; do
  "$guest-linux-gnu-gcc" -shared -fPIC -O2 -Wall -pthread \
    -o "rootfs/usr/local/lib/libblsysv-$guest.so" "$repo/preload/sysv.c" -ldl
done

# Copy DroidSpaces + WinHub overlay
cp -a "$repo/rootfs/." rootfs/
chmod 0440 rootfs/etc/sudoers.d/winhub
chmod 0755 rootfs/usr/local/bin/*

# Ensure /sbin/init exists (mandatory for DroidSpaces)
if [ ! -e rootfs/sbin/init ] && [ ! -L rootfs/sbin/init ]; then
  mkdir -p rootfs/sbin
  ln -sfn /usr/lib/systemd/systemd rootfs/sbin/init
fi

# Standard mountpoints & directories
mkdir -p rootfs/dev rootfs/proc rootfs/sys rootfs/tmp rootfs/root rootfs/run/user rootfs/home/winhub
chmod 1777 rootfs/tmp

# Hostname, hosts, DNS, machine-id, dynamic linker config
printf 'winhub-droidspaces\n' > rootfs/etc/hostname
cat > rootfs/etc/hosts <<'EOF'
127.0.0.1 localhost winhub-droidspaces
::1       localhost ip6-localhost ip6-loopback
EOF
rm -f rootfs/etc/machine-id rootfs/etc/resolv.conf
head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n' > rootfs/etc/machine-id
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > rootfs/etc/resolv.conf
printf '/usr/local/lib\n/usr/lib\n/usr/lib32\n' > rootfs/etc/ld.so.conf
rm -f rootfs/etc/ld.so.cache

# Ensure Android network groups & default winhub user exist
grep -q '^aid_inet:' rootfs/etc/group || printf 'aid_inet:x:3003:root,winhub\n' >> rootfs/etc/group
grep -q '^aid_net_raw:' rootfs/etc/group || printf 'aid_net_raw:x:3004:root,winhub\n' >> rootfs/etc/group
grep -q '^droidspaces-gpu:' rootfs/etc/group || printf 'droidspaces-gpu:x:3005:root,winhub\n' >> rootfs/etc/group
if ! grep -q '^winhub:' rootfs/etc/passwd; then
  printf 'winhub:x:1000:1000:WinHub Gaming User:/home/winhub:/bin/bash\n' >> rootfs/etc/passwd
  printf 'winhub:x:1000:\n' >> rootfs/etc/group
  printf 'winhub::19000:0:99999:7:::\n' >> rootfs/etc/shadow
fi

# Enable systemd-networkd for DroidSpaces NAT networking
mkdir -p rootfs/etc/systemd/system/multi-user.target.wants
ln -sfn /usr/lib/systemd/system/systemd-networkd.service \
  rootfs/etc/systemd/system/multi-user.target.wants/systemd-networkd.service

# Run pacman hook equivalents inside rootfs under qemu-aarch64-static
proot -q "$(command -v qemu-aarch64-static)" -r rootfs -w / -b /dev -b /proc /bin/bash -c '
  export PATH=/usr/bin:/bin
  mkdir -p /usr/lib/gdk-pixbuf-2.0/2.10.0
  update-mime-database /usr/share/mime || true
  gdk-pixbuf-query-loaders --update-cache || true
  glib-compile-schemas /usr/share/glib-2.0/schemas || true
  fc-cache -f || true
  for d in /usr/share/icons/*/; do [ -f "$d/index.theme" ] && gtk-update-icon-cache -q -t -f "$d" || true; done
  rm -rf /root/.cache
' >/dev/null

echo "== [8/8] Packaging DroidSpaces rootfs (.tar.xz)..."
tar -C rootfs -cf - . | xz -T0 -6 -c > "$out"
ls -lh "$out"

if [ -n "$img_out" ]; then
  echo "== Creating sparse ext4 image ($img_size_mb MB) at $img_out..."
  mkdir -p "$(dirname "$img_out")"
  truncate -s "${img_size_mb}M" "$img_out"
  mke2fs -t ext4 -d rootfs -L winhub-rootfs -F "$img_out"
  ls -lh "$img_out"
fi
