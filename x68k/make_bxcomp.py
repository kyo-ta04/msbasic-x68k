#!/usr/bin/env python3
"""Generate BXCOMP.BAS (Human68k BCOMP) from the flagship
master redesign/rvm/bcomp.bas by tail substitution only:
kernel POKE/DATA and tape-port I/O become DOS channel I/O.
The compiler body is byte-identical to the master."""
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE.parent / "redesign/rvm/bcomp.bas"
DST = HERE / "BXCOMP.BAS"


def main() -> int:
    lines = SRC.read_text().splitlines()
    out = []
    for ln in lines:
        m = re.match(r"^(\d+) ", ln)
        num = int(m.group(1)) if m else -1
        if num == 10:
            out.append("10 ' BXCOMP.BAS -- MBC2 COMPILER FOR HUMAN68K")
        elif num == 20:
            out.append("20 ' DERIVED FROM BCOMP.BAS (TAIL SWAP ONLY):")
            out.append("25 ' DOS CHANNEL I/O, BYTE-MATCHES BCOMP.PY")
        elif num in (150, 160, 170):
            if num == 150:
                out += [
                    '150 PRINT "BXCOMP -- MBC2 COMPILER"',
                    '155 INPUT "SOURCE";SF$',
                    '160 INPUT "OUTPUT (.UNT)";DF$',
                    '178 OB$=""',
                ]
        elif 900 <= num <= 950:
            continue  # tape kernel DATA
        elif num == 200:
            out.append('200 OPEN SF$ FOR INPUT AS #1')
        elif "TS=6: GOSUB *TSL: GOSUB *TREW" in ln:
            # pass rewinds (300, 660): reopen the source
            out.append(ln.replace(
                "TS=6: GOSUB *TSL: GOSUB *TREW",
                "CLOSE #1: OPEN SF$ FOR INPUT AS #1"))
        elif num == 410:
            out.append('410 OPEN DF$ FOR OUTPUT AS #2: TU=0')
        elif num == 790:
            out.append('790 PRINT #2,OB$;: CLOSE #2: '
                       'PRINT "BXCOMP DONE";CB;"CODE BYTES"')
        elif num == 7000:
            out.append("7000 *RDL: EF=0: IF EOF(1) THEN EF=1: RETURN")
            out.append("7010 LINE INPUT #1,L$")
            out.append("7060 GOTO *RD3")
        elif 7010 <= num <= 7060:
            continue  # kernel line reader
        elif num in (60110, 60120, 60210, 60310):
            continue  # tape port POKEs (*TSL/*TNEW/*TREW = RETURN)
        elif num == 60410:
            out.append('60410 OB$=OB$+CHR$(TV): '
                       'IF LEN(OB$)>=200 THEN PRINT #2,OB$;: OB$=""')
        else:
            out.append(ln)
    text = "\r\n".join(out) + "\r\n"
    DST.write_bytes(text.encode("ascii"))
    print(f"wrote {DST} ({len(out)} lines, {len(text)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
