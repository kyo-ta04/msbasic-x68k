; AUTO / EDIT / DELETE line editors (the tail of the
; former 70-ext1-direct.asm, split at r28-64k Step 5
; when SYSTEMH was cut into its own part; text and
; position unchanged).
;---------------------------------------------------------------------
; AUTO / EDIT / DELETE -- the DOS-BASIC line editors
; (2026-12-07, DOS-feel batch).  Direct mode only (?ID in a
; program).  All three end at READY: they overwrite BUF, so
; the rest of the direct line they were typed on is moot.
;---------------------------------------------------------------------

; EDNUM -- D0.W as decimal digits at (A1)+ (no terminator).
; Clobbers D0, D1, D3.
EDNUM   MOVE.W  D0,D1
        MOVEQ   #0,D3
EDN1    MOVEQ   #0,D0
        MOVE.W  D1,D0
        DIVU    #10,D0          ; low=quotient, high=remainder
        MOVE.W  D0,D1
        SWAP    D0
        ADDI.B  #$30,D0
        MOVE.W  D0,-(SP)
        ADDQ.W  #1,D3
        TST.W   D1
        BNE     EDN1
EDN2    MOVE.W  (SP)+,D0
        MOVE.B  D0,(A1)+
        SUBQ.W  #1,D3
        BNE     EDN2
        RTS

; EDTXT -- detokenize the line at A0 into BUF in LIST form
; (the separator space only when the body does not start
; with one, exactly as LSTLP prints).  Out: D2.W = length,
; BUF NUL-terminated, A0 preserved.
EDTXT   MOVE.L  A0,-(SP)
        LEA     BUF,A3
        CMPI.B  #$20,6(A0)
        BEQ.S     EDTX1
        MOVE.B  #$20,(A3)+
EDTX1   LEA     6(A0),A1
        MOVE.B  #1,LSTBUF(A5)
        BSR     LSTTXT
        CLR.B   LSTBUF(A5)
        CLR.B   (A3)
        MOVE.L  A3,D2
        SUBI.L  #BUF,D2
        MOVEA.L (SP)+,A0
        RTS

; EDMAKE -- BUF := "<D0.W><BUF text>": shift the D2.W bytes
; (plus NUL) right by 8, write the digits, copy back.
EDMAKE  MOVE.W  D0,-(SP)
        LEA     BUF,A0
        LEA     8(A0),A1
        MOVE.W  D2,D1
EDMK1   MOVE.B  (A0,D1.W),D0
        MOVE.B  D0,(A1,D1.W)
        SUBQ.W  #1,D1
        BCC     EDMK1
        LEA     BUF,A1
        MOVE.W  (SP)+,D0
        BSR     EDNUM
        LEA     BUF+8,A0
EDMK2   MOVE.B  (A0)+,D0
        MOVE.B  D0,(A1)+
        BNE     EDMK2
        RTS

; EDSTORE -- store BUF's "NNN text" (MAIN's numbered path).
EDSTORE LEA     BUF,A6
        SUBA.L  #$01,A6
        BSR     CHRGET
        BSR     LINGET
        BSR     CRUNCH
        BSR     STORE
        RTS

; AUTO [start][,increment] -- prompt with successive line
; numbers; an existing line is pre-filled for editing, an
; empty entry skips the number, CTRL-C ends AUTO (the
; INLIN break lands at READY).  Defaults: increment 10,
; start = last line + increment (10 on an empty program).
AUTOH   CMPI.W  #$FFFF,CURLIN(A5)
        BNE     IDERR
        MOVE.W  #10,AUTOI(A5)
        MOVE.W  #0,AUTON(A5)
        BSR     RN_ISDIG
        BNE.S   AU_P1
        BSR     LINGET
        MOVE.W  LINNUM(A5),AUTON(A5)
AU_P1   CMPI.B  #$2C,D0
        BNE.S   AU_PD
        BSR     CHRGET
        BSR     RN_ISDIG
        BNE     SNERR
        BSR     LINGET
        MOVE.W  LINNUM(A5),AUTOI(A5)
        TST.W   AUTOI(A5)
        BEQ     FCERR
AU_PD   BSR     FS_END
        TST.W   AUTON(A5)
        BNE.S   AU_LP
        MOVEA.L TXTTAB(A5),A0
        MOVEQ   #0,D0
AU_WLK  MOVE.L  (A0),D1
        BEQ.S   AU_WDN
        MOVE.W  4(A0),D0
        MOVEA.L D1,A0
        BRA     AU_WLK
AU_WDN  ADD.W   AUTOI(A5),D0
        MOVE.W  D0,AUTON(A5)
AU_LP   MOVE.W  AUTON(A5),D0
        CMPI.W  #65530,D0
        BCC     READY
        MOVE.W  D0,LINNUM(A5)
        MOVEQ   #0,D0
        MOVE.W  AUTON(A5),D0
        BSR     PRTDEC
        BSR     FNDLIN
        BEQ.S   AU_EX
        MOVE.B  #$20,D0         ; GW-BASIC's prompt gap (an
        BSR     MONCOUT         ; existing line's prefill
                                ; carries its own separator)
        BSR     INLIN
        TST.W   D0
        BEQ.S   AU_NX
        MOVE.W  D0,D2
        BRA.S   AU_ST
AU_EX   BSR     EDTXT
        BSR     INLINP
        MOVE.W  D0,D2
AU_ST   MOVE.W  AUTON(A5),D0
        BSR     EDMAKE
        BSR     EDSTORE
AU_NX   MOVE.W  AUTON(A5),D0
        ADD.W   AUTOI(A5),D0
        MOVE.W  D0,AUTON(A5)
        BRA     AU_LP

; EDIT n -- show line n pre-filled for editing; Enter
; stores it (erasing the whole text deletes the line, as
; typing the bare number does), CTRL-C leaves it untouched.
EDITH   CMPI.W  #$FFFF,CURLIN(A5)
        BNE     IDERR
        BSR     RN_ISDIG
        BNE     SNERR
        BSR     LINGET
        BSR     FS_END
        BSR     FNDLIN
        BNE     USERR
        MOVEQ   #0,D0
        MOVE.W  LINNUM(A5),D0
        BSR     PRTDEC
        BSR     EDTXT
        BSR     INLINP
        MOVE.W  D0,D2
        MOVE.W  LINNUM(A5),D0
        BSR     EDMAKE
        BSR     EDSTORE
        BRA     READY

; DELETE [lo][-][hi] -- delete a line range (GW-BASIC
; forms: n, n-m, n-, -m).  Each deletion restarts the
; walk, since STORE slides the text.
DELETEH CMPI.W  #$FFFF,CURLIN(A5)
        BNE     IDERR
        MOVE.W  #0,DELLO(A5)
        MOVE.W  #65535,DELHI(A5)
        CMPI.B  #MINUTK,D0      ; '-' arrives as the minus
        BEQ.S   DL_RNG          ; token in crunched text
        BSR     RN_ISDIG
        BNE     SNERR
        BSR     LINGET
        MOVE.W  LINNUM(A5),DELLO(A5)
        MOVE.W  LINNUM(A5),DELHI(A5)
        CMPI.B  #MINUTK,D0
        BNE.S   DL_END
DL_RNG  MOVE.W  #65535,DELHI(A5)    ; open end unless digits follow
        BSR     CHRGET
        BSR     RN_ISDIG
        BNE.S   DL_END
        BSR     LINGET
        MOVE.W  LINNUM(A5),DELHI(A5)
DL_END  BSR     FS_END
DL_WLK  MOVEA.L TXTTAB(A5),A0
DL_LP   MOVE.L  (A0),D0
        BEQ     READY
        MOVE.W  4(A0),D0
        CMP.W   DELHI(A5),D0
        BHI     READY
        CMP.W   DELLO(A5),D0
        BCS.S   DL_NX
        MOVE.W  D0,LINNUM(A5)
        CLR.B   BUF
        BSR     STORE
        BRA     DL_WLK
DL_NX   MOVEA.L (A0),A0
        BRA     DL_LP
