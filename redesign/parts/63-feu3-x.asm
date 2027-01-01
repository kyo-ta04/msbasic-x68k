; FE_U3 (EXT flavour) -- function dispatch, third table:
; CHR$, and the EXT functions (USR, DEEK, ...) onward.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
FE_U3   CMPI.B  #$C7,D0         ; CHR$
        BEQ   FE_CHR
        CMPI.B  #$B7,D0         ; USR (EXT1: live; a stub in the
        BEQ   FE_USR            ; faithful flavour)
        CMPI.B  #$CC,D0         ; DEEK (EXT1)
        BEQ   FE_DEEK
        CMPI.B  #$CE,D0         ; LEEK (EXT1)
        BEQ   FE_LEEK
        CMPI.B  #$D0,D0         ; INSTR (EXT1)
        BEQ   FE_INSTR
        CMPI.B  #$D4,D0         ; SHL (R2.6 batch 1)
        BEQ   FE_SHL
        CMPI.B  #$D5,D0         ; SHR (R2.6 batch 1)
        BEQ   FE_SHR
        CMPI.B  #$D8,D0         ; HEX$ (R2.6 batch 2)
        BEQ   FE_HEXS
        CMPI.B  #$D9,D0         ; BIN$ (R2.6 batch 2)
        BEQ   FE_BINS
        CMPI.B  #$DE,D0         ; SPACE$ (R2.6 batch 5)
        BEQ   FE_SPC
        CMPI.B  #$DF,D0         ; VARPTR (R2.6 batch 6)
        BEQ   FE_VPTR
        CMPI.B  #$E1,D0         ; ROL16 (R2.6a item 4)
        BEQ   FE_ROL16
        CMPI.B  #$E2,D0         ; ROR16 (R2.6a item 4)
        BEQ   FE_ROR16
        CMPI.B  #$E3,D0         ; MKI$ (stage 2)
        BEQ   FE_MKI
        CMPI.B  #$E4,D0         ; CVI (stage 2)
        BEQ   FE_CVI
        CMPI.B  #$E5,D0         ; MKF$ (stage 2)
        BEQ   FE_MKF
        CMPI.B  #$E6,D0         ; CVF (stage 2)
        BEQ   FE_CVF
        CMPI.B  #$E7,D0         ; EOF (stage 2; handler in the
        BEQ   FE_EOF            ; direct part, [V] stubs it)
        CMPI.B  #$E8,D0         ; INPUT$ (stage 2; ditto)
        BEQ   FE_INPS
        CMPI.B  #$F4,D0         ; STRING$ (2026-12-07)
        BEQ   FE_STRG
        BRA     SNERR
