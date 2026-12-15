#!/usr/bin/env python3
"""Patch Godot 4.7.2 non-Gradle AndroidManifest.xml duplicate provider authority bug.

Godot 4.7.2's binary manifest patcher rewrites all <provider android:authorities>
entries to "<package>.fileprovider", clobbering androidx.startup.InitializationProvider
(which must use "<package>.androidx-startup") and causing Android PackageInstaller to
fail with INSTALL_FAILED_CONFLICTING_PROVIDER ("App not installed").

Usage:
    python3 scripts/tools/fix_apk_manifest.py <path/to/app.apk>
"""

import os
import shutil
import struct
import sys
import tempfile
import zipfile


RES_XML_TYPE = 0x0003
RES_STRING_POOL_TYPE = 0x0001
RES_XML_START_ELEMENT_TYPE = 0x0102


def _encode_utf16_entry(text: str) -> bytes:
    raw = text.encode("utf-16le")
    nchars = len(raw) // 2
    if nchars >= 0x8000:
        header = struct.pack("<HH", 0x8000 | (nchars >> 16), nchars & 0xFFFF)
    else:
        header = struct.pack("<H", nchars)
    return header + raw + b"\x00\x00"


def _encode_utf8_entry(text: str) -> bytes:
    u16_len = len(text.encode("utf-16le")) // 2
    raw = text.encode("utf-8")
    u8_len = len(raw)
    out = bytearray()
    if u16_len >= 0x80:
        out.append(0x80 | (u16_len >> 8))
        out.append(u16_len & 0xFF)
    else:
        out.append(u16_len)
    if u8_len >= 0x80:
        out.append(0x80 | (u8_len >> 8))
        out.append(u8_len & 0xFF)
    else:
        out.append(u8_len)
    out.extend(raw)
    out.append(0)
    return bytes(out)


def parse_string_pool(chunk: bytes):
    ctype, hlen, clen = struct.unpack_from("<HHI", chunk, 0)
    assert ctype == RES_STRING_POOL_TYPE, f"Expected StringPool, got {hex(ctype)}"
    scount, stcount, flags, soff, st_off = struct.unpack_from("<IIIII", chunk, 8)
    is_utf8 = bool(flags & (1 << 8))
    offsets = list(struct.unpack_from(f"<{scount}I", chunk, hlen))
    style_offsets = list(struct.unpack_from(f"<{stcount}I", chunk, hlen + 4 * scount))
    strings = []
    for o in offsets:
        p = soff + o
        if is_utf8:
            u16len = chunk[p]
            p += 1
            if u16len & 0x80:
                p += 1
            u8len = chunk[p]
            p += 1
            if u8len & 0x80:
                u8len = ((u8len & 0x7F) << 8) | chunk[p]
                p += 1
            s = chunk[p : p + u8len].decode("utf-8", errors="strict")
        else:
            u16len = struct.unpack_from("<H", chunk, p)[0]
            p += 2
            if u16len & 0x8000:
                u16len = ((u16len & 0x7FFF) << 16) | struct.unpack_from("<H", chunk, p)[0]
                p += 2
            s = chunk[p : p + u16len * 2].decode("utf-16le", errors="strict")
        strings.append(s)
    styles_blob = chunk[st_off:] if (stcount > 0 and st_off > 0) else b""
    return {
        "hlen": hlen,
        "flags": flags,
        "is_utf8": is_utf8,
        "strings": strings,
        "style_offsets": style_offsets,
        "styles_blob": styles_blob,
    }


def rebuild_string_pool(pool: dict) -> bytes:
    hlen = pool["hlen"]
    flags = pool["flags"]
    is_utf8 = pool["is_utf8"]
    strings = pool["strings"]
    style_offsets = pool["style_offsets"]
    styles_blob = pool["styles_blob"]

    encoded = bytearray()
    offsets = []
    for s in strings:
        offsets.append(len(encoded))
        encoded.extend(_encode_utf8_entry(s) if is_utf8 else _encode_utf16_entry(s))
    while len(encoded) % 4 != 0:
        encoded.append(0)

    scount = len(strings)
    stcount = len(style_offsets)
    strings_start = hlen + 4 * scount + 4 * stcount
    styles_start = (strings_start + len(encoded)) if stcount > 0 else 0

    body = bytearray()
    for o in offsets:
        body.extend(struct.pack("<I", o))
    for o in style_offsets:
        body.extend(struct.pack("<I", o))
    body.extend(encoded)
    if stcount > 0:
        body.extend(styles_blob)
    while (hlen + len(body)) % 4 != 0:
        body.append(0)

    chunk_size = hlen + len(body)
    header = struct.pack(
        "<HHIIIIIII",
        RES_STRING_POOL_TYPE,
        hlen,
        chunk_size,
        scount,
        stcount,
        flags,
        strings_start,
        styles_start,
        0,
    )[:hlen]
    return header + bytes(body)


def inspect_providers(axml: bytes):
    ftype, fhlen, fsize = struct.unpack_from("<HHI", axml, 0)
    assert ftype == RES_XML_TYPE, f"Not an AXML file: {hex(ftype)}"
    assert fsize == len(axml), f"AXML length mismatch: header={fsize} actual={len(axml)}"

    pos = fhlen
    strings = []
    package_name = ""
    providers = []

    while pos < len(axml):
        ctype, hlen, clen = struct.unpack_from("<HHI", axml, pos)
        assert clen > 0, f"Zero-length chunk at {pos}"
        if ctype == RES_STRING_POOL_TYPE:
            strings = parse_string_pool(axml[pos : pos + clen])["strings"]
        elif ctype == RES_XML_START_ELEMENT_TYPE:
            ns, name, attr_start, attr_size, attr_count = struct.unpack_from("<IIHHH", axml, pos + hlen)
            tname = strings[name] if name < len(strings) else ""
            ap = pos + hlen + 20
            attrs = {}
            for i in range(attr_count):
                off = ap + i * attr_size
                a_ns, a_name, a_raw, a_size, a_res0, a_type, a_data = struct.unpack_from("<IIIHBBI", axml, off)
                an = strings[a_name] if a_name < len(strings) else ""
                attrs[an] = {
                    "offset": off,
                    "raw": a_raw,
                    "type": a_type,
                    "data": a_data,
                    "str": strings[a_data] if (a_type == 3 and a_data < len(strings)) else None,
                }
            if tname == "manifest" and "package" in attrs and attrs["package"]["str"]:
                package_name = attrs["package"]["str"]
            elif tname == "provider":
                providers.append(
                    {
                        "name": attrs.get("name", {}).get("str", ""),
                        "authorities_attr": attrs.get("authorities"),
                    }
                )
        pos += clen

    assert pos == len(axml), f"Trailing AXML bytes: pos={pos} len={len(axml)}"
    return package_name, providers


def patch_manifest_bytes(axml: bytes) -> bytes:
    ftype, fhlen, fsize = struct.unpack_from("<HHI", axml, 0)
    assert ftype == RES_XML_TYPE and fsize == len(axml)

    package_name, providers = inspect_providers(axml)
    if not package_name:
        raise RuntimeError("Could not determine package name from AndroidManifest.xml")

    sp_type, sp_hlen, sp_clen = struct.unpack_from("<HHI", axml, fhlen)
    assert sp_type == RES_STRING_POOL_TYPE
    pool = parse_string_pool(axml[fhlen : fhlen + sp_clen])
    rest = bytearray(axml[fhlen + sp_clen :])
    rest_base = fhlen + sp_clen

    used_indices = {}
    for p in providers:
        auth = p["authorities_attr"]
        if auth is None:
            continue
        idx = auth["data"]
        used_indices[idx] = used_indices.get(idx, 0) + 1

    patched_any = False
    for p in providers:
        pname = p["name"]
        auth = p["authorities_attr"]
        if auth is None or auth["type"] != 3:
            continue
        if pname == "androidx.startup.InitializationProvider":
            desired = f"{package_name}.androidx-startup"
            cur = auth["str"]
            if cur != desired:
                idx = auth["data"]
                if used_indices.get(idx, 0) == 1:
                    # Safe in-place replacement of this provider's dedicated string entry
                    pool["strings"][idx] = desired
                else:
                    # Shared string index: append a new string and point this attribute to it
                    new_idx = len(pool["strings"])
                    pool["strings"].append(desired)
                    rel_off = auth["offset"] - rest_base
                    struct.pack_into("<I", rest, rel_off + 8, new_idx)   # rawValue
                    struct.pack_into("<I", rest, rel_off + 16, new_idx)  # typedValue.data
                patched_any = True
                print(f"Patched {pname} authority: {cur!r} -> {desired!r}")

    if not patched_any:
        print("Manifest provider authorities already unique; no changes needed.")
        return axml

    new_sp = rebuild_string_pool(pool)
    new_size = fhlen + len(new_sp) + len(rest)
    new_header = struct.pack("<HHI", RES_XML_TYPE, fhlen, new_size)
    out = new_header + new_sp + bytes(rest)

    # Strict self-verification on patched AXML
    pkg2, provs2 = inspect_providers(out)
    assert pkg2 == package_name
    seen = set()
    for p in provs2:
        auth_val = p["authorities_attr"]["str"] if p["authorities_attr"] else None
        print(f"  Verified provider: {p['name']} -> authorities={auth_val!r}")
        if auth_val:
            assert auth_val not in seen, f"Duplicate provider authority still present: {auth_val}"
            seen.add(auth_val)
    return out


def patch_apk(apk_path: str) -> None:
    if not os.path.isfile(apk_path):
        raise FileNotFoundError(apk_path)

    with zipfile.ZipFile(apk_path, "r") as zin:
        manifest_bytes = zin.read("AndroidManifest.xml")
        patched_manifest = patch_manifest_bytes(manifest_bytes)
        if patched_manifest == manifest_bytes:
            return

        tmp_fd, tmp_path = tempfile.mkstemp(suffix=".apk", dir=os.path.dirname(os.path.abspath(apk_path)))
        os.close(tmp_fd)
        try:
            with zipfile.ZipFile(tmp_path, "w") as zout:
                for info in zin.infolist():
                    # Strip old v1 signature entries; apksigner will re-sign cleanly after zipalign.
                    if info.filename.startswith("META-INF/") and info.filename.endswith((".SF", ".RSA", ".DSA", ".EC", "MANIFEST.MF")):
                        continue
                    data = patched_manifest if info.filename == "AndroidManifest.xml" else zin.read(info.filename)
                    new_info = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                    new_info.compress_type = info.compress_type
                    new_info.external_attr = info.external_attr
                    zout.writestr(new_info, data, compress_type=info.compress_type)
            shutil.move(tmp_path, apk_path)
        finally:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <path/to/app.apk>", file=sys.stderr)
        sys.exit(2)
    patch_apk(sys.argv[1])
