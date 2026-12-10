#!/usr/bin/env python3
"""Make a Deepwild APK show up on Android TV / Google TV home screens (e.g. Sony Bravia).

Godot's quick (non-gradle) Android export ignores "show in Android TV", so this
patches the compiled AndroidManifest.xml inside the unsigned APK:
  * adds <category android:name="android.intent.category.LEANBACK_LAUNCHER"/>
    next to the normal LAUNCHER category, so the TV launcher lists the game;
  * adds <uses-feature android:name="android.hardware.touchscreen" android:required="false"/>
    and the same for "android.software.leanback", so TVs are not filtered out.
Then it rewrites the APK with stored files aligned (4 bytes, 4096 for .so).
Sign the result afterwards (build_release_apk.sh does).

    python3 tools/android/tv_manifest.py in.apk out.apk
"""
import struct
import sys
import zipfile

RES_XML_START_ELEMENT = 0x0102
RES_XML_END_ELEMENT = 0x0103
LEANBACK = "android.intent.category.LEANBACK_LAUNCHER"
LAUNCHER = "android.intent.category.LAUNCHER"


def read_pool(data, off):
    typ, hsize, size, count, styles, flags, sstart, stystart = struct.unpack_from("<HHIIIIII", data, off)
    assert typ == 0x0001, "string pool expected"
    utf8 = bool(flags & 0x100)
    offs = struct.unpack_from("<%dI" % count, data, off + hsize)
    strings = []
    for o in offs:
        p = off + sstart + o
        if utf8:
            n = data[p]; p += 1
            if n & 0x80: p += 1
            n = data[p]; p += 1
            if n & 0x80:
                n = ((n & 0x7F) << 8) | data[p]; p += 1
            strings.append(data[p:p + n].decode("utf-8"))
        else:
            n = struct.unpack_from("<H", data, p)[0]; p += 2
            if n & 0x8000:
                n = ((n & 0x7FFF) << 16) | struct.unpack_from("<H", data, p)[0]; p += 2
            strings.append(data[p:p + n * 2].decode("utf-16le"))
    return dict(typ=typ, hsize=hsize, size=size, styles=styles, flags=flags,
                utf8=utf8, strings=strings, sstart=sstart, stystart=stystart, off=off)


def encode_str(s, utf8):
    if utf8:
        b = s.encode("utf-8")
        assert len(s) < 128 and len(b) < 128
        return bytes([len(s), len(b)]) + b + b"\0"
    b = s.encode("utf-16le")
    return struct.pack("<H", len(s)) + b + b"\0\0"


def add_strings(data, pool, new):
    """Append strings at the end of the pool (indices of old strings stay put)."""
    assert pool["styles"] == 0, "styled string pools are not handled"
    off, hsize = pool["off"], pool["hsize"]
    count = len(pool["strings"])
    old_offs = list(struct.unpack_from("<%dI" % count, data, off + hsize))
    sdata = bytearray(data[off + pool["sstart"]:off + pool["size"]])
    # trim padding after the last string so appended offsets stay right
    last = pool["strings"][-1]
    end = old_offs[-1] + len(encode_str(last, pool["utf8"]))
    sdata = sdata[:end]
    first_new = count
    for s in new:
        old_offs.append(len(sdata))
        sdata += encode_str(s, pool["utf8"])
    while len(sdata) % 4:
        sdata += b"\0"
    total = len(old_offs)
    sstart = hsize + 4 * total
    size = sstart + len(sdata)
    head = struct.pack("<HHIIIIII", 0x0001, hsize, size, total, 0, pool["flags"], sstart, 0)
    chunk = head + data[off + 28:off + hsize] + struct.pack("<%dI" % total, *old_offs) + bytes(sdata)
    return data[:off] + chunk + data[off + pool["size"]:], first_new, size - pool["size"]


def elements(data, start):
    p = start
    while p < len(data):
        typ, hsize, size = struct.unpack_from("<HHI", data, p)
        yield p, typ, hsize, size
        p += size


def patch(manifest):
    data = bytes(manifest)
    typ, hsize, total = struct.unpack_from("<HHI", data, 0)
    assert typ == 0x0003, "not a binary AndroidManifest.xml"
    pool = read_pool(data, hsize)
    S = pool["strings"]
    if LEANBACK in S:
        return manifest, False
    new = [LEANBACK, "android.hardware.touchscreen", "android.software.leanback"]
    data, first, grow = add_strings(data, pool, new)
    i_leanback, i_touch, i_lb_soft = first, first + 1, first + 2
    i_launcher = S.index(LAUNCHER)
    i_feature = S.index("uses-feature")
    i_name = S.index("name")
    i_required = S.index("required") if "required" in S else None

    body_start = hsize + pool["size"] + grow
    out = bytearray(data[:body_start])
    cat_copy = None
    feature_copy = None
    inserted_features = False
    pending_cat = False
    els = list(elements(data, body_start))
    for idx, (p, typ, h, size) in enumerate(els):
        chunk = bytearray(data[p:p + size])
        out += chunk
        if typ == RES_XML_START_ELEMENT:
            ns, name, astart, asize, acount = struct.unpack_from("<IIHHH", chunk, 16)
            attrs = []
            for a in range(acount):
                ap = 16 + astart + a * asize
                attrs.append(struct.unpack_from("<IIIHBBI", chunk, ap))
            if any(at[2] == i_launcher for at in attrs):
                # the <category LAUNCHER> start; its end element follows
                cat_copy = (bytearray(chunk), bytearray(data[els[idx + 1][0]:els[idx + 1][0] + els[idx + 1][3]]))
                pass
                pending_cat = True
                continue
            if name == i_feature and feature_copy is None and i_required is not None:
                if any(at[1] == i_required for at in attrs):
                    feature_copy = (bytearray(chunk), bytearray(data[els[idx + 1][0]:els[idx + 1][0] + els[idx + 1][3]]))
        if typ == RES_XML_END_ELEMENT and pending_cat:
            pending_cat = False
            start, end = cat_copy
            start = bytearray(start)
            ns, name, astart, asize, acount = struct.unpack_from("<IIHHH", start, 16)
            for a in range(acount):
                ap = 16 + astart + a * asize
                at = list(struct.unpack_from("<IIIHBBI", start, ap))
                if at[2] == i_launcher:
                    at[2] = i_leanback
                    at[6] = i_leanback
                    struct.pack_into("<IIIHBBI", start, ap, *at)
            out += start + end
        if typ == RES_XML_END_ELEMENT and feature_copy and not inserted_features:
            inserted_features = True
            for string_idx in (i_touch, i_lb_soft):
                start, end = feature_copy
                start = bytearray(start)
                ns, name, astart, asize, acount = struct.unpack_from("<IIHHH", start, 16)
                # keep one "name" attribute and one "required" attribute
                keep = []
                for a in range(acount):
                    ap = 16 + astart + a * asize
                    keep.append(list(struct.unpack_from("<IIIHBBI", start, ap)))
                req = [at for at in keep if at[1] == i_required][0]
                req[6] = 0  # required="false"
                nm = list(req)
                nm[1] = i_name
                nm[2] = string_idx
                nm[4] = 0; nm[5] = 0x03; nm[6] = string_idx  # TYPE_STRING
                # attributes must be sorted by resource id: name (0x01010003) before required (0x0101028e)
                new_attrs = [nm, req]
                head = bytearray(start[:16 + astart])
                struct.pack_into("<H", head, 16 + 12, 2)  # attributeCount
                struct.pack_into("<HHH", head, 16 + 14, 0, 0, 0)  # id/class/style index
                attrs_b = b"".join(struct.pack("<IIIHBBI", *at) for at in new_attrs)
                elem = head + attrs_b
                struct.pack_into("<I", elem, 4, len(elem))
                out += elem + end
    assert cat_copy is not None, "no LAUNCHER category found"
    struct.pack_into("<I", out, 4, len(out))
    return bytes(out), True


def rewrite_apk(src, dst):
    zin = zipfile.ZipFile(src)
    zout = zipfile.ZipFile(dst, "w")
    changed = False
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename == "AndroidManifest.xml":
            data, changed = patch(data)
        ni = zipfile.ZipInfo(info.filename, date_time=info.date_time)
        ni.compress_type = info.compress_type
        ni.external_attr = info.external_attr
        if info.compress_type == zipfile.ZIP_STORED:
            align = 4096 if info.filename.endswith(".so") else 4
            # local header = 30 bytes + name + extra; pad extra so data starts aligned
            base = zout.fp.tell() + 30 + len(info.filename.encode("utf-8"))
            pad = (-base) % align
            ni.extra = b"\0" * pad
        zout.writestr(ni, data)
    zout.close()
    return changed


if __name__ == "__main__":
    print("TV launcher added" if rewrite_apk(sys.argv[1], sys.argv[2]) else "already TV ready")
