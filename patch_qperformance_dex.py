#!/usr/bin/env python3
"""
Binary-patch work/QPerformance.jar so all `native_perf_*` methods in
Lcom/qualcomm/qti/Performance; become safe Dalvik no-op stubs instead of
throwing UnsatisfiedLinkError on non-Qualcomm (Apple M6) hardware.
"""
import hashlib
import struct
import sys
import zipfile
import zlib

SRC_JAR = sys.argv[1] if len(sys.argv) > 1 else "work/QPerformance.jar"
DST_JAR = sys.argv[2] if len(sys.argv) > 2 else "work/patches/QPerformance.jar"

ACC_NATIVE = 0x0100


def read_uleb128(buf, pos):
    res = 0
    shift = 0
    while True:
        b = buf[pos]
        pos += 1
        res |= (b & 0x7F) << shift
        if not (b & 0x80):
            return res, pos
        shift += 7


def write_uleb128(val):
    out = bytearray()
    while True:
        b = val & 0x7F
        val >>= 7
        if val:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def make_code_item(registers_size, ins_size, insns_u16):
    # code_item header: registers_size(H), ins_size(H), outs_size(H), tries_size(H), debug_info_off(I), insns_size(I)
    hdr = struct.pack("<HHHHII", registers_size, ins_size, 0, 0, 0, len(insns_u16))
    body = b"".join(struct.pack("<H", x) for x in insns_u16)
    raw = hdr + body
    # 4-byte align
    if len(raw) % 4:
        raw += b"\x00" * (4 - (len(raw) % 4))
    return raw


def count_ins_regs(params, is_static):
    n = 0 if is_static else 1
    for p in params:
        n += 2 if p in ("J", "D") else 1
    return n


def main():
    with zipfile.ZipFile(SRC_JAR, "r") as zin:
        dex = bytearray(zin.read("classes.dex"))
        other_files = [(i, zin.read(i.filename)) for i in zin.infolist() if i.filename != "classes.dex"]

    # Parse DEX header tables
    (
        str_cnt, str_off,
        typ_cnt, typ_off,
        pro_cnt, pro_off,
        fld_cnt, fld_off,
        mth_cnt, mth_off,
        cls_cnt, cls_off,
        data_size, data_off,
    ) = struct.unpack_from("<14I", dex, 56)

    strs = []
    for i in range(str_cnt):
        o = struct.unpack_from("<I", dex, str_off + i * 4)[0]
        _, p = read_uleb128(dex, o)
        e = dex.index(0, p)
        strs.append(dex[p:e].decode("utf-8", "replace"))
    typs = [strs[struct.unpack_from("<I", dex, typ_off + i * 4)[0]] for i in range(typ_cnt)]

    protos = []
    for i in range(pro_cnt):
        _, rt, po = struct.unpack_from("<III", dex, pro_off + i * 12)
        params = []
        if po:
            cnt = struct.unpack_from("<I", dex, po)[0]
            for j in range(cnt):
                params.append(typs[struct.unpack_from("<H", dex, po + 4 + j * 2)[0]])
        protos.append((typs[rt], params))

    mth_info = {}
    for i in range(mth_cnt):
        cidx, pidx, nidx = struct.unpack_from("<HHI", dex, mth_off + i * 8)
        mth_info[i] = (typs[cidx], strs[nidx], protos[pidx])

    # Find Lcom/qualcomm/qti/Performance; class_def
    target_cls_def_idx = None
    target_class_data_off = None
    for i in range(cls_cnt):
        cidx = struct.unpack_from("<I", dex, cls_off + i * 32)[0]
        if typs[cidx] == "Lcom/qualcomm/qti/Performance;":
            target_cls_def_idx = i
            target_class_data_off = struct.unpack_from("<I", dex, cls_off + i * 32 + 24)[0]
            break
    assert target_class_data_off, "Performance class_data_off not found"

    # Parse class_data_item
    pos = target_class_data_off
    sf_cnt, pos = read_uleb128(dex, pos)
    if_cnt, pos = read_uleb128(dex, pos)
    dm_cnt, pos = read_uleb128(dex, pos)
    vm_cnt, pos = read_uleb128(dex, pos)

    sfields = []
    for _ in range(sf_cnt):
        d, pos = read_uleb128(dex, pos)
        a, pos = read_uleb128(dex, pos)
        sfields.append((d, a))
    ifields = []
    for _ in range(if_cnt):
        d, pos = read_uleb128(dex, pos)
        a, pos = read_uleb128(dex, pos)
        ifields.append((d, a))

    def read_methods(cnt, p):
        res = []
        idx = 0
        for _ in range(cnt):
            d, p = read_uleb128(dex, p)
            a, p = read_uleb128(dex, p)
            co, p = read_uleb128(dex, p)
            idx += d
            res.append([idx, d, a, co])
        return res, p

    dmethods, pos = read_methods(dm_cnt, pos)
    vmethods, pos = read_methods(vm_cnt, pos)

    # Align end of dex to 4 bytes before appending new code_items + new class_data_item
    if len(dex) % 4:
        dex.extend(b"\x00" * (4 - (len(dex) % 4)))

    patched = 0
    for mlist in (dmethods, vmethods):
        for m in mlist:
            midx, d, acc, co = m
            cls_name, mname, (rt, params) = mth_info[midx]
            if mname.startswith("native_") and (acc & ACC_NATIVE):
                is_static = bool(acc & 0x0008)
                ins = count_ins_regs(params, is_static)
                if rt == "V":
                    regs = max(ins, 1)
                    insns = [0x000E]  # return-void
                elif rt == "D":
                    regs = max(ins, 2)
                    insns = [0x0016, 0x0000, 0x0010]  # const-wide/16 v0, 0; return-wide v0
                elif rt == "I":
                    regs = max(ins, 1)
                    insns = [0x0012, 0x000F]  # const/4 v0, 0; return v0
                elif rt == "Ljava/lang/String;":
                    # Return defVal (second param, if 2 String params) or null
                    regs = max(ins, 1)
                    if mname == "native_perf_get_prop" and len(params) == 2:
                        # params are (this=regs-3, prop=regs-2, defVal=regs-1) -> return-object v(regs-1)
                        def_reg = regs - 1
                        insns = [0x0011 | (def_reg << 8)]  # return-object v(def_reg)
                    else:
                        insns = [0x0012, 0x0011]  # const/4 v0, 0; return-object v0
                else:
                    regs = max(ins, 1)
                    insns = [0x0012, 0x000F]

                code_off = len(dex)
                dex.extend(make_code_item(regs, ins, insns))
                m[2] = acc & ~ACC_NATIVE
                m[3] = code_off
                patched += 1
                print(f"  Patched {mname} ({rt}) -> code_off={hex(code_off)} regs={regs} ins={ins}")

    print(f"Total native_perf_* methods patched: {patched}")

    # Append new class_data_item at end of dex
    new_class_data_off = len(dex)
    cd = bytearray()
    cd.extend(write_uleb128(sf_cnt))
    cd.extend(write_uleb128(if_cnt))
    cd.extend(write_uleb128(dm_cnt))
    cd.extend(write_uleb128(vm_cnt))
    for d, a in sfields:
        cd.extend(write_uleb128(d))
        cd.extend(write_uleb128(a))
    for d, a in ifields:
        cd.extend(write_uleb128(d))
        cd.extend(write_uleb128(a))
    for mlist in (dmethods, vmethods):
        for midx, d, acc, co in mlist:
            cd.extend(write_uleb128(d))
            cd.extend(write_uleb128(acc))
            cd.extend(write_uleb128(co))
    dex.extend(cd)
    if len(dex) % 4:
        dex.extend(b"\x00" * (4 - (len(dex) % 4)))

    # Point class_def to new_class_data_off
    struct.pack_into("<I", dex, cls_off + target_cls_def_idx * 32 + 24, new_class_data_off)

    # Update header file_size, data_size, sha1, adler32
    new_file_size = len(dex)
    new_data_size = new_file_size - data_off
    struct.pack_into("<I", dex, 32, new_file_size)
    struct.pack_into("<I", dex, 104, new_data_size)
    dex[12:32] = hashlib.sha1(dex[32:]).digest()
    struct.pack_into("<I", dex, 8, zlib.adler32(dex[12:]) & 0xFFFFFFFF)

    with zipfile.ZipFile(DST_JAR, "w", compression=zipfile.ZIP_STORED) as zout:
        zout.writestr("classes.dex", bytes(dex))
        for info, content in other_files:
            zout.writestr(info, content)
    print("Wrote patched jar:", DST_JAR)


if __name__ == "__main__":
    main()
