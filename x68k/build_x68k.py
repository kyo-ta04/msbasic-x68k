#!/usr/bin/env python3
"""MS-BASIC 68K Human68k (.X) spike build.

Concatenates the rd-c part list (redesign/msbasic68k-rd-c.asm)
with spike substitutions, assembles with HAS060.X under run68,
links with HLK.X.  Flagship parts are read, never modified;
rd-c pin is untouched by construction.
"""
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REDESIGN = HERE.parent / "redesign"
import os
TOOLS = Path(os.environ.get(
    "X68K_TOOLS", Path.home() / "workspace/x68k-tools/bin"))

SUBS = {
    "parts/10-config-rd.asm": HERE / "10-config-x68k.asm",
    "parts/30-entry-rd.asm": HERE / "30-entry-x68k.asm",
    "parts/50-machine.asm": HERE / "50-machine-x68k.asm",
    "parts/65-banner-c.asm": HERE / "65-banner-x68k.asm",
    # file family stubbed in stage 1 (no disk access yet):
    "parts/70-ext1-direct.asm": HERE / "70-ext1-file-x68k.asm",
    "parts/70-ext1-filecore.asm": None,
    "parts/70-ext1-drive.asm": None,
    "parts/70-ext1-system.asm": None,   # SYSTEMH is in the filestub
    "parts/70d-renum-org.asm": None,    # RENUM inline, no $7200 ORG
    "parts/99-end.asm": None,           # replaced by END START below
}


def xform_a3v(text: str) -> str:
    """44-core-a3-v for DOS: banner only with -v (X68VERB),
    READY choke always exits via RVM_END."""
    lines = []
    for ln in text.splitlines():
        if "$80E10C" in ln and "MOVE.B" in ln:
            ln = "        TST.B   X68VERB\n        BEQ.W   RVM_BOOT"
        elif "$80E10C" in ln:
            continue
        if "CMPI.B  #1,D0" in ln:
            continue
        if "BEQ     RVM_BOOT" in ln:
            continue
        ln = ln.replace("BNE     RVM_END", "BRA     RVM_END")
        lines.append(ln)
    return "\n".join(lines)


def xform_rvm(text: str, loader_name="71-rvm-x68k.asm") -> str:
    """71-rvm.asm for DOS: strip the absolute VM-geometry /
    tape / shell-window EQUs (config-rvm-x68k replaces the
    geometry) and swap the RVM_BOOT..RVM_EXIT tape loader
    section for 71-rvm-x68k.asm."""
    drop = ("VMVARS", "VMVSTK", "VMFORST", "RVMFORP", "VMCTL",
            "UVSTK", "UVPOOL", "ARENAB", "ARENAE", "TPDATA",
            "TPSTAT", "TPSLOT", "TPCMD", "TPLEN",
            "RVM_TAPE_SLOT", "RVMCTL", "RVMSTAT", "TAILLEN",
            "TAILDAT")
    lines = [ln for ln in text.splitlines()
             if not (ln.split()[:1] and ln.split()[0] in drop
                     and "EQU" in ln)]
    text = "\n".join(lines)
    loader = (HERE / loader_name).read_text()
    text, n = re.subn(r"\nRVM_BOOT .*?RVM_HALT BRA    RVM_HALT\n"
                      r"\n*(?:RVM_UNITXT.*?RVM_LDTXT[^\n]*\n"
                      r"(?:[ \t]+EVEN\n)?)?",
                      "\n" + loader.replace("\\", "\\\\") + "\n",
                      text, flags=re.S)
    assert n == 1, f"loader section swap: {n}"
    return text


def xform_rvm_hi(text: str) -> str:
    """Drop the flagship hi ORG line (any address: $7940 in
    R2.8, $79C8 after the 2026-12-17 overlap fix + R1/R3).
    Regex, not exact string, so future ORG moves do not
    silently break the .X layout; assert exactly one drop."""
    lines, dropped = [], 0
    for ln in text.splitlines():
        if re.match(r"\s*ORG\s+\$[0-9A-Fa-f]+\s*(;.*)?$", ln):
            dropped += 1
            continue
        lines.append(ln)
    assert dropped == 1, f"rvm-hi ORG lines dropped: {dropped}"
    return "\n".join(lines)


def fix_comment_space(text: str) -> str:
    """HAS060 rejects `MOVE.L (SP)+,TEMPPT(A5); comment`
    (comment glued to a closing paren).  Insert a space
    before a comment semicolon that directly follows `)`.
    Only the comment-start semicolon is touched; semicolons
    inside quoted strings are left alone."""
    out = []
    for ln in text.splitlines():
        in_q = False
        for i, ch in enumerate(ln):
            if ch == '"':
                in_q = not in_q
            elif ch == ";" and not in_q:
                if i > 0 and ln[i - 1] == ")":
                    ln = ln[:i] + " " + ln[i:]
                break
        out.append(ln)
    return "\n".join(out)


def widen(text: str) -> str:
    """HAS plain Bxx is a short branch; asm68k-py auto-sizes.
    Widen branches to the far error/exit funnels."""
    return re.sub(r"\b(BRA|BEQ|BNE|BCS|BCC|BMI|BPL|BHI|BLS|BGT|"
                  r"BLE|BGE|BLT|BVS|BVC)([ \t]+)"
                  r"(SNERR|FCERR|TMERR|RVM_END|RVM_NEXT)\b",
                  r"\1.W\2\3", text)


def rvm_extra(loader_name="71-rvm-x68k.asm") -> str:
    """Parts appended for the rvm variant, before END."""
    parts = REDESIGN / "parts"
    out = ["; --- parts/71-rvm.asm (x68k transform)",
           widen(xform_rvm((parts / "71-rvm.asm").read_text(), loader_name)),
           "; --- parts/71-rvm-s2.inc",
           widen((parts / "71-rvm-s2.inc").read_text()),
           "; --- 71-rvm-fileio-x68k.asm + flagship INPUT/MKI$ tail",
           (HERE / "71-rvm-fileio-x68k.asm").read_text()]
    fileio = (parts / "71-rvm-fileio.asm").read_text()
    out.append(fileio[fileio.index("\nRVM_INPUT"):])
    out += ["; --- parts/71-rvm-hi.asm (ORG dropped)",
            widen(xform_rvm_hi((parts / "71-rvm-hi.asm").read_text()))]
    return "\n".join(out)


def main() -> int:
    variant = sys.argv[1] if len(sys.argv) > 1 else "interp"
    assert variant in ("interp", "rvm", "bxcomp"), variant
    name = {"interp": "MSBASIC", "rvm": "RVM",
            "bxcomp": "BXCOMP"}[variant]
    subs = dict(SUBS)
    if variant in ("rvm", "bxcomp"):
        subs["parts/44-core-a3.asm"] = "A3V"
        subs["parts/65-banner-c.asm"] = HERE / (
            "65-banner-bxcomp-x68k.asm" if variant == "bxcomp"
            else "65-banner-rvm-x68k.asm")
        subs["parts/70-ext1-edit.asm"] = None  # [V]: no editors
    top = (REDESIGN / "msbasic68k-rd-c.asm").read_text()
    parts = re.findall(r'INCLUDE\s+"([^"]+)"', top)
    out = ["; GENERATED by x68k-spike/build_x68k.py -- do not edit.",
           f"; rd-c part list, Human68k {variant} variant."]
    for p in parts:
        if p in subs:
            sub = subs[p]
            label = sub if isinstance(sub, str) else \
                (sub.name if sub else "(dropped)")
            out.append(f"; --- {p} -> {label}")
            if sub == "A3V":
                out.append(xform_a3v(
                    (REDESIGN / "parts/44-core-a3-v.asm").read_text()))
            elif sub is not None:
                out.append(sub.read_text())
                if variant in ("rvm", "bxcomp") and p == "parts/10-config-rd.asm":
                    out.append((HERE / "10-config-rvm-x68k.asm")
                               .read_text())
        else:
            out.append(f"; --- {p}")
            out.append((REDESIGN / p).read_text())
    if variant in ("rvm", "bxcomp"):
        out.append(rvm_extra("71-rvm-bxcomp-x68k.asm"
                             if variant == "bxcomp"
                             else "71-rvm-x68k.asm"))
    if variant == "bxcomp":
        unit = (HERE / "BXCOMP.UNT").read_bytes()
        lines = ["; --- BXCOMP.UNT embedded (stage3c B)",
                 "BXCOMP_UNIT"]
        for i in range(0, len(unit), 16):
            lines.append("        DC.B    " + ",".join(
                f"${c:02X}" for c in unit[i:i+16]))
        lines.append("BXCOMP_UNIT_END")
        out.append("\n".join(lines))
    out.append("        END     START")
    src = HERE / f"{name}.s"
    src.write_text(fix_comment_space("\n".join(out)))
    print(f"source: {src} ({src.stat().st_size} bytes, {len(parts)} parts)")

    for cmd in (
        [str(TOOLS / "run68"), str(TOOLS / "HAS060.X"),
         "-o", f"{name}.o", f"{name}.s"],
        [str(TOOLS / "run68"), str(TOOLS / "HLK.X"),
         f"{name}.o", "-o", f"{name}.X"],
    ):
        print("+", " ".join(cmd[1:]))
        r = subprocess.run(cmd, cwd=HERE, capture_output=True, text=True, encoding="cp932", errors="replace")
        sys.stdout.write(r.stdout)
        sys.stderr.write(r.stderr)
        if r.returncode != 0:
            print(f"FAIL exit={r.returncode}")
            return r.returncode
    x = HERE / (f"{name}.X")
    print(f"built: {x} ({x.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
