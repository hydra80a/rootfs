#!/usr/bin/env python3
"""Generate a DroidSpaces-compatible rootfs.json from a built rootfs tarball."""
import argparse
import datetime
import hashlib
import json
import os


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    p = argparse.ArgumentParser(description="Generate DroidSpaces rootfs.json")
    p.add_argument("--tarball", required=True, help="Path to the .tar.xz rootfs archive")
    p.add_argument("--url", required=True, help="Public download URL for the archive")
    p.add_argument("--output", default="rootfs.json", help="Output JSON file path")
    p.add_argument("--name", default="WinHub Gaming (Arch ARM)")
    p.add_argument("--author", default="hydra80a")
    p.add_argument("--distro", default="Arch Linux ARM")
    p.add_argument(
        "--description",
        default="WinHub gaming rootfs for DroidSpaces: Arch Linux ARM aarch64, Turnip KGSL Vulkan, Gamescope, Xwayland, GTK2/GStreamer compat, SysV IPC shims, and native ARM64 Steam installer.",
    )
    p.add_argument("--arch", default="aarch64")
    args = p.parse_args()

    entry = {
        "name": args.name,
        "author": args.author,
        "distro": args.distro,
        "description": args.description,
        "architecture": args.arch,
        "download_url": args.url,
        "sha256": sha256_file(args.tarball),
        "size_bytes": os.path.getsize(args.tarball),
        "build_date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d"),
    }

    with open(args.output, "w", encoding="utf-8") as f:
        json.dump([entry], f, indent=2)
        f.write("\n")

    print(f"Wrote {args.output}: size={entry['size_bytes']} sha256={entry['sha256']}")


if __name__ == "__main__":
    main()
