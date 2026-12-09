#!/usr/bin/env python3
r"""
KONG_MUSIC IPA Builder & Tweak Injector (Windows / macOS / Linux)
------------------------------------------------------------------
Safely injects KongMusicPlus.dylib + KONG_MUSIC branding (name + Gorilla icon)
into your local YouTube-Music-Ultimate .ipa WITHOUT ever uploading Google's
proprietary .ipa to GitHub.

Output: c:\Users\Acer\Downloads\KONG_MUSIC.ipa (ready for Sideloadly!)
"""

import argparse
import os
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

DEFAULT_BASE_IPA = r"c:\Users\Acer\Downloads\YouTube-Music-Ultimate-IPAOMTK.com.ipa"
DEFAULT_OUT_IPA = r"c:\Users\Acer\Downloads\KONG_MUSIC.ipa"
DEFAULT_DYLIB_URL = "https://github.com/Call-Me-Jr-KR/test/releases/download/kong-music-dylib-latest/KongMusicPlus.dylib"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_ICON_SRC = os.path.normpath(
    os.path.join(SCRIPT_DIR, "..", "Resources", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")
)

DYLIB_INSTALL_PATH = "@rpath/KongMusicPlus.dylib"
LC_LOAD_WEAK_DYLIB = 0x80000018
MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19


def download_dylib(url: str, dest_path: str) -> None:
    print(f"[1/6] Downloading latest KongMusicPlus.dylib from GitHub Release...")
    req = urllib.request.Request(url, headers={"User-Agent": "KONG_MUSIC-Injector/1.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = resp.read()
    if len(data) < 4096 or struct.unpack_from("<I", data, 0)[0] != MH_MAGIC_64:
        raise RuntimeError("Downloaded file is not a valid ARM64 Mach-O dylib!")
    with open(dest_path, "wb") as f:
        f.write(data)
    print(f"      Downloaded {len(data) // 1024} KB OK.")


def inject_weak_dylib_macho(binary_path: str, dylib_path: str) -> None:
    """Cleanly appends LC_LOAD_WEAK_DYLIB to a 64-bit ARM64 Mach-O header."""
    with open(binary_path, "rb") as f:
        data = bytearray(f.read())

    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != MH_MAGIC_64:
        raise RuntimeError(f"Unsupported Mach-O magic 0x{magic:08x} (expected 64-bit ARM64 0xfeedfacf)")

    cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIII", data, 4)

    off = 32
    min_sect_off = len(data)
    already_present = False

    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd in (0x0C, LC_LOAD_WEAK_DYLIB, 0x8000001F):
            str_off = struct.unpack_from("<I", data, off + 8)[0]
            end = data.find(b"\x00", off + str_off, off + cmdsize)
            existing = data[off + str_off : end].decode("utf-8", errors="ignore")
            if existing == dylib_path:
                already_present = True
        if cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            sect_off = off + 72
            for _s in range(nsects):
                file_off = struct.unpack_from("<I", data, sect_off + 48)[0]
                if 0 < file_off < min_sect_off:
                    min_sect_off = file_off
                sect_off += 80
        off += cmdsize

    if already_present:
        print(f"      {dylib_path} is already present in Mach-O load commands.")
        return

    # Build LC_LOAD_WEAK_DYLIB load command (24-byte header + null-terminated path padded to 8 bytes)
    name_bytes = dylib_path.encode("utf-8") + b"\x00"
    raw_len = 24 + len(name_bytes)
    cmdsize = (raw_len + 7) & ~7
    pad_len = cmdsize - raw_len

    cmd_blob = struct.pack(
        "<IIIIII",
        LC_LOAD_WEAK_DYLIB,  # cmd
        cmdsize,             # cmdsize
        24,                  # dylib.name.offset
        2,                   # dylib.timestamp
        0x00010000,          # dylib.current_version (1.0.0)
        0x00010000,          # dylib.compatibility_version (1.0.0)
    ) + name_bytes + (b"\x00" * pad_len)

    insert_pos = 32 + sizeofcmds
    free_padding = min_sect_off - insert_pos
    if free_padding < cmdsize:
        raise RuntimeError(f"Not enough Mach-O header padding ({free_padding} < {cmdsize} bytes)!")

    # Verify target padding slice is zeroed
    if any(b != 0 for b in data[insert_pos : insert_pos + cmdsize]):
        raise RuntimeError("Mach-O header padding region is not empty — aborting to protect binary!")

    data[insert_pos : insert_pos + cmdsize] = cmd_blob
    struct.pack_into("<II", data, 16, ncmds + 1, sizeofcmds + cmdsize)

    with open(binary_path, "wb") as f:
        f.write(data)
    print(f"      Patched Mach-O cleanly (+{cmdsize}B LC_LOAD_WEAK_DYLIB, {free_padding - cmdsize}B padding left).")


def generate_resized_icons(src_png: str, app_dir: str) -> None:
    """Generates iOS Home Screen PNG icons (120, 180, 152, 167px) from 1024px source."""
    targets = [
        ("KongIcon60x60@2x.png", 120),
        ("KongIcon60x60@3x.png", 180),
        ("KongIcon76x76@2x.png", 152),
        ("KongIcon83.5x83.5@2x.png", 167),
    ]
    try:
        from PIL import Image
        img = Image.open(src_png).convert("RGBA")
        for fname, px in targets:
            resized = img.resize((px, px), Image.LANCZOS)
            resized.save(os.path.join(app_dir, fname), "PNG")
        print("      Generated Gorilla icons via Pillow.")
        return
    except ImportError:
        pass

    # Built-in Windows PowerShell .NET System.Drawing fallback (zero external dependencies!)
    if os.name == "nt":
        ps_lines = [
            "Add-Type -AssemblyName System.Drawing",
            f"$src = [System.Drawing.Image]::FromFile('{src_png.replace(chr(39), chr(39)*2)}')",
        ]
        for fname, px in targets:
            dst = os.path.join(app_dir, fname).replace("'", "''")
            ps_lines.append(
                f"$bmp = New-Object System.Drawing.Bitmap({px}, {px}); "
                f"$g = [System.Drawing.Graphics]::FromImage($bmp); "
                f"$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic; "
                f"$g.DrawImage($src, 0, 0, {px}, {px}); "
                f"$bmp.Save('{dst}', [System.Drawing.Imaging.ImageFormat]::Png); "
                f"$g.Dispose(); $bmp.Dispose()"
            )
        ps_lines.append("$src.Dispose()")
        subprocess.run(["powershell", "-NoProfile", "-Command", "\n".join(ps_lines)], check=True)
        print("      Generated Gorilla icons via Windows .NET System.Drawing.")
    else:
        for fname, _ in targets:
            shutil.copy2(src_png, os.path.join(app_dir, fname))


def patch_branding(app_dir: str, app_name: str, bundle_id: str, icon_src: str) -> None:
    info_path = os.path.join(app_dir, "Info.plist")
    with open(info_path, "rb") as f:
        pl = plistlib.load(f)

    pl["CFBundleDisplayName"] = app_name
    pl["CFBundleName"] = app_name
    if bundle_id:
        pl["CFBundleIdentifier"] = bundle_id

    if icon_src and os.path.exists(icon_src):
        generate_resized_icons(icon_src, app_dir)
        # Remove CFBundleIconName so iOS uses our custom loose PNGs instead of Google's Assets.car
        pl["CFBundleIcons"] = {
            "CFBundlePrimaryIcon": {
                "CFBundleIconFiles": ["KongIcon60x60"],
                "UIPrerenderedIcon": True,
            }
        }
        pl["CFBundleIcons~ipad"] = {
            "CFBundlePrimaryIcon": {
                "CFBundleIconFiles": ["KongIcon60x60", "KongIcon76x76", "KongIcon83.5x83.5"],
                "UIPrerenderedIcon": True,
            }
        }

    with open(info_path, "wb") as f:
        plistlib.dump(pl, f, fmt=plistlib.FMT_BINARY)

    # Update localized InfoPlist.strings (th.lproj, en.lproj, etc.) so iOS Home Screen shows KONG_MUSIC in Thai!
    updated_lproj = 0
    for entry in os.listdir(app_dir):
        if entry.endswith(".lproj"):
            ips = os.path.join(app_dir, entry, "InfoPlist.strings")
            if os.path.isfile(ips):
                try:
                    with open(ips, "rb") as f:
                        s_pl = plistlib.load(f)
                    if isinstance(s_pl, dict):
                        s_pl["CFBundleDisplayName"] = app_name
                        s_pl["CFBundleName"] = app_name
                        with open(ips, "wb") as f:
                            plistlib.dump(s_pl, f, fmt=plistlib.FMT_BINARY)
                        updated_lproj += 1
                except Exception:
                    pass
    print(f"      Updated Info.plist + {updated_lproj} localized InfoPlist.strings -> {app_name}")


def strip_old_signatures_and_extensions(app_dir: str) -> None:
    # Remove App Extensions (PlugIns / Watch / Extensions) so Sideloadly free Apple ID
    # never hits IXErrorDomain bundle-ID prefix mismatches and doesn't waste the 3-App-ID limit!
    removed_ext = []
    for folder in ("PlugIns", "Watch", "Extensions"):
        p = os.path.join(app_dir, folder)
        if os.path.isdir(p):
            shutil.rmtree(p, ignore_errors=True)
            removed_ext.append(folder)
    if removed_ext:
        print(f"      Removed App Extensions ({', '.join(removed_ext)}) for clean Sideloadly install.")

    removed = 0
    for root, dirs, _ in os.walk(app_dir):
        if "_CodeSignature" in dirs:
            shutil.rmtree(os.path.join(root, "_CodeSignature"), ignore_errors=True)
            dirs.remove("_CodeSignature")
            removed += 1
    print(f"      Cleared {removed} old _CodeSignature folders for clean Sideloadly signing.")


def build_ipa(base_ipa: str, out_ipa: str, dylib_src: str, dylib_url: str, app_name: str, bundle_id: str, icon_src: str) -> None:
    if not os.path.isfile(base_ipa):
        raise FileNotFoundError(f"Base IPA not found: {base_ipa}")

    tmp_dir = tempfile.mkdtemp(prefix="kong_music_build_")
    try:
        # 1. Obtain KongMusicPlus.dylib
        if dylib_src and os.path.isfile(dylib_src):
            print(f"[1/6] Using local dylib: {dylib_src}")
            dylib_local = dylib_src
        else:
            dylib_local = os.path.join(tmp_dir, "KongMusicPlus.dylib")
            download_dylib(dylib_url, dylib_local)

        # 2. Extract base IPA & remember original POSIX permission bits
        print(f"[2/6] Extracting base IPA: {os.path.basename(base_ipa)}...")
        extract_dir = os.path.join(tmp_dir, "extracted")
        orig_perms = {}
        with zipfile.ZipFile(base_ipa, "r") as z:
            for zi in z.infolist():
                orig_perms[zi.filename] = zi.external_attr
            z.extractall(extract_dir)

        payload_dir = os.path.join(extract_dir, "Payload")
        apps = [d for d in os.listdir(payload_dir) if d.endswith(".app")]
        if not apps:
            raise RuntimeError("No .app bundle found inside Payload/")
        app_dir = os.path.join(payload_dir, apps[0])
        fw_dir = os.path.join(app_dir, "Frameworks")
        os.makedirs(fw_dir, exist_ok=True)

        # 3. Copy KongMusicPlus.dylib & inject into main ARM64 executable
        print("[3/6] Injecting KongMusicPlus.dylib into YouTubeMusic Mach-O binary...")
        shutil.copy2(dylib_local, os.path.join(fw_dir, "KongMusicPlus.dylib"))

        with open(os.path.join(app_dir, "Info.plist"), "rb") as f:
            exec_name = plistlib.load(f)["CFBundleExecutable"]
        main_binary = os.path.join(app_dir, exec_name)
        inject_weak_dylib_macho(main_binary, DYLIB_INSTALL_PATH)

        # 4. Patch KONG_MUSIC branding (display name + Gorilla icon + co-install bundle ID)
        print(f"[4/6] Applying branding ({app_name} + Gorilla icon)...")
        patch_branding(app_dir, app_name=app_name, bundle_id=bundle_id, icon_src=icon_src)

        # 5. Strip App Extensions & stale code signatures for Sideloadly
        print("[5/6] Preparing clean bundle for Sideloadly...")
        strip_old_signatures_and_extensions(app_dir)

        # 6. Repackage into KONG_MUSIC.ipa (preserving iOS POSIX executable permissions!)
        print(f"[6/6] Packaging {out_ipa}...")
        os.makedirs(os.path.dirname(os.path.abspath(out_ipa)), exist_ok=True)
        if os.path.exists(out_ipa):
            os.remove(out_ipa)
        with zipfile.ZipFile(out_ipa, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=1) as zout:
            for root, dirs, files in os.walk(extract_dir):
                for fn in files:
                    full = os.path.join(root, fn)
                    rel = os.path.relpath(full, extract_dir).replace("\\", "/")
                    zi = zipfile.ZipInfo(rel)
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    if rel in orig_perms and orig_perms[rel]:
                        zi.external_attr = orig_perms[rel]
                    elif fn.endswith(".dylib") or fn == exec_name:
                        zi.external_attr = 0o100755 << 16
                    else:
                        zi.external_attr = 0o100644 << 16
                    with open(full, "rb") as fsrc:
                        zout.writestr(zi, fsrc.read())

        size_mb = os.path.getsize(out_ipa) / (1024 * 1024)
        print(f"\nSUCCESS! Built {out_ipa} ({size_mb:.1f} MB)")
        print("Ready to drag-and-drop into Sideloadly!")
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="Inject KongMusicPlus.dylib into YouTube Music Ultimate IPA")
    parser.add_argument("--ipa", default=DEFAULT_BASE_IPA, help="Path to base YouTube Music Ultimate .ipa")
    parser.add_argument("--out", default=DEFAULT_OUT_IPA, help="Output path for KONG_MUSIC.ipa")
    parser.add_argument("--dylib", default="", help="Optional local path to KongMusicPlus.dylib")
    parser.add_argument("--dylib-url", default=DEFAULT_DYLIB_URL, help="Download URL for KongMusicPlus.dylib")
    parser.add_argument("--name", default="KONG_MUSIC", help="Display name on iOS Home Screen")
    parser.add_argument("--bundle-id", default="com.kongmusic.youtubemusic", help="Bundle ID (allows installing alongside original app)")
    parser.add_argument("--icon", default=DEFAULT_ICON_SRC, help="Path to 1024x1024 PNG app icon")
    args = parser.parse_args()
    build_ipa(args.ipa, args.out, args.dylib, args.dylib_url, args.name, args.bundle_id, args.icon)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"\nERROR: {exc}", file=sys.stderr)
        sys.exit(1)
