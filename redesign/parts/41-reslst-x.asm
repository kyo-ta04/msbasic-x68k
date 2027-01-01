; NOTE: no part-head EVEN here -- this file CONTINUES the
; RESLST byte stream begun in 40-core-a.asm; a pad byte
; would corrupt every keyword after the seam (R2.5 lesson).
        DC.B    "G",$CF          ; GO
        DC.B    "DEE",$CB        ; DEEK   (EXT1, $CC)
        DC.B    "DOK",$C5        ; DOKE   (EXT1, $CD)
        DC.B    "LEE",$CB        ; LEEK   (EXT1, $CE)
        DC.B    "LOK",$C5        ; LOKE   (EXT1, $CF)
        DC.B    "INST",$D2       ; INSTR  (EXT1, $D0)
        DC.B    "ELS",$C5        ; ELSE   (EXT1, $D1)
        DC.B    "MO",$C4         ; MOD    (R2-M3, $D2; D2 adopts
                                ; the BASIC-80 operator -- appended
                                ; at the end so no existing token
                                ; is renumbered)
        DC.B    $DC              ; \      (R2-M3, $D3; the single
                                ; character $5C with its high bit)
        DC.B    "SH",$CC         ; SHL    (R2.6 batch 1, $D4)
        DC.B    "SH",$D2         ; SHR    (R2.6 batch 1, $D5)
        DC.B    $80              ; (was ROL, $D6: retired R2.7;
                                ; the slot stays so no later
                                ; token renumbers, and the empty
                                ; entry can never match)
        DC.B    $80              ; (was ROR, $D7: retired R2.7)
        DC.B    "HEX",$A4        ; HEX$   (R2.6 batch 2, $D8)
        DC.B    "BIN",$A4        ; BIN$   (R2.6 batch 2, $D9)
        DC.B    "PUS",$C8        ; PUSH   (R2.6 batch 3, $DA)
        DC.B    "PO",$D0         ; POP    (R2.6 batch 3, $DB)
        DC.B    "SWA",$D0        ; SWAP   (R2.6 batch 4, $DC)
        DC.B    "RENU",$CD       ; RENUM  (R2.6 renum, $DD)
        DC.B    "SPACE",$A4      ; SPACE$ (R2.6 batch 5, $DE)
        DC.B    "VARPT",$D2       ; VARPTR (R2.6 batch 6, $DF)
        DC.B    $A7              ; '      (R2.6 close-2, $E0; the
                                ; single character $27 with its
                                ; high bit -- the ' comment token)
        DC.B    "ROL1",$B6       ; ROL16  (R2.6a item 4, $E1)
        DC.B    "ROR1",$B6       ; ROR16  (R2.6a item 4, $E2)
        DC.B    "MKI",$A4        ; MKI$   (stage 2, $E3)
        DC.B    "CV",$C9         ; CVI    (stage 2, $E4)
        DC.B    "MKF",$A4        ; MKF$   (stage 2, $E5)
        DC.B    "CV",$C6         ; CVF    (stage 2, $E6)
        DC.B    "EO",$C6         ; EOF    (stage 2, $E7)
        DC.B    "INPUT",$A4      ; INPUT$ (stage 2, $E8; the
                                ; MATCHKW INPUT guard keeps the
                                ; plain INPUT word from eating
                                ; this one's prefix)
        DC.B    "LIN",$C5        ; LINE   (stage 2, $E9; only
                                ; LINE INPUT# is implemented)
        DC.B    "FILE",$D3       ; FILES  (R2.6b, $EA)
        DC.B    "KIL",$CC        ; KILL   (R2.6b, $EB)
        DC.B    "WRIT",$C5       ; WRITE  (R2.6b, $EC; only
                                ; WRITE# is implemented)
        DC.B    "SYSTE",$CD      ; SYSTEM (R2.6b, $ED; exit to
                                ; the shell)
        DC.B    "WHIL",$C5       ; WHILE  (R2.7, $EE)
        DC.B    "WEN",$C4        ; WEND   (R2.7, $EF)
        DC.B    "EXI",$D4        ; EXIT   (R2.7, $F0; EXIT FOR /
                                ; EXIT WHILE by the next token)
        DC.B    "AUT",$CF        ; AUTO   (2026-12-07, $F1)
        DC.B    "EDI",$D4        ; EDIT   (2026-12-07, $F2)
        DC.B    "DELET",$C5      ; DELETE (2026-12-07, $F3)
        DC.B    "STRING",$A4     ; STRING$ (2026-12-07, $F4)
        DC.B    $00              ; end of list
                                ; EXT1 pad: the words above now
                                ; add an odd 129 bytes, so one
                                ; pad byte follows the
                                ; terminator.  The pad comes and
                                ; goes with the count's parity;
                                ; check_parity is the guard.
        DC.B    $00              ; pad
