; FETCH (EXT flavour) -- statement fetch: the ELSE token
; skips the rest of the line; all else joins the shared
; FETCH path.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
        CMPI.B  #$D1,D0         ; ELSE token (EXT1): a stray ELSE
        BEQ   FT_ELSE           ; skips the rest of the line (REMH
                                ; does it, via the EXT1 part)
        CMPI.B  #$CD,D0         ; DOKE token (EXT1)
        BEQ   FT_DOKE
        CMPI.B  #$CF,D0         ; LOKE token (EXT1)
        BEQ   FT_LOKE
        CMPI.B  #$DA,D0         ; PUSH token (R2.6 batch 3)
        BEQ   FT_PUSH
        CMPI.B  #$DB,D0         ; POP token (R2.6 batch 3)
        BEQ   FT_POP
        CMPI.B  #$DC,D0         ; SWAP token (R2.6 batch 4)
        BEQ   FT_SWAP
        CMPI.B  #$DD,D0         ; RENUM token (R2.6 renum)
        BEQ   FT_RENUM
        CMPI.B  #$E9,D0         ; LINE token (stage 2): only
        BEQ   FT_LINE           ; LINE INPUT# is implemented
        CMPI.B  #$EA,D0         ; FILES token (R2.6b)
        BEQ   FT_FILES
        CMPI.B  #$EB,D0         ; KILL token (R2.6b)
        BEQ   FT_KILL
        CMPI.B  #$EC,D0         ; WRITE token (R2.6b): WRITE#
        BEQ   FT_WRITE
        CMPI.B  #$ED,D0         ; SYSTEM token (R2.6b)
        BEQ   FT_SYSTEM
        CMPI.B  #WHILTK,D0      ; WHILE token (R2.7)
        BEQ   FT_WHILE
        CMPI.B  #WENDTK,D0      ; WEND token (R2.7)
        BEQ   FT_WEND
        CMPI.B  #EXITTK,D0      ; EXIT token (R2.7)
        BEQ   FT_EXIT
        CMPI.B  #AUTOTK,D0      ; AUTO token (2026-12-07)
        BEQ   FT_AUTO
        CMPI.B  #EDITTK,D0      ; EDIT token (2026-12-07)
        BEQ   FT_EDIT
        CMPI.B  #DELTK,D0       ; DELETE token (2026-12-07)
        BEQ   FT_DELETE
        CMPI.B  #QUOTK,D0       ; ' comment token (R2.6 close-2):
        BEQ   FT_QUOT           ; REMH skips the line's rest
        CMPI.B  #LBLTK,D0       ; label marker (R2.6 batch 4;
                                ; $DE since the renum batch)
        BEQ   FT_LBL
        CMPI.B  #NEWK,D0
        BHI     SNERR           ; a token, but not a statement token
        MOVEQ   #0,D1
        MOVE.B  D0,D1
        SUBI.W  #$80,D1         ; statement index 0..34
        ADD.W   D1,D1
        ADD.W   D1,D1           ; *4: STMDSP holds longwords
        LEA     STMDSP(PC),A0
        ADDA.W  D1,A0
        MOVEA.L (A0),A0
        ; R2.13 batch2: CHRGET inlined (hot path)
CGFP1   ADDQ.L  #1,A6          ; prime the next char for the handler
        MOVE.B  (A6),D0
        BEQ.S     CGFPD
        CMPI.B  #$20,D0
        BEQ.S     CGFP1
        CMPI.B  #$3A,D0
CGFPD   JSR     (A0)            ; handler returns here...
