; File family -- Human68k (.X) variant, stage 2a LOAD/SAVE.
; Semantics and grammar follow the flagship (70-ext1-direct
; .asm): LOAD "name" / SAVE "name" with a string expression,
; program text is LIST form, CRLF-terminated (canonical).
; The name is a Human68k path as-is (no slot forms, no A:/B:
; slot bands, no .BAS fallback in 2a).  A missing LOAD file
; is ?FC before SCRATCH, so the program stays intact.
; Channel family (OPEN etc.) is stage 2b: still ?SN here.
; DOS calls probed 2026-12-15 (probe4.s): _CREATE $FF3C,
; _OPEN $FF3D, _CLOSE $FF3E, _READ $FF3F, _WRITE $FF40,
; handle last on the stack, negative return = error.
        EVEN

; X68FSPEC -- parse the filespec string expression into
; X68NAME (NUL-terminated, max 127 chars).  D0 primed at
; the terminator on return (FSPEC's contract).
X68FSPEC BSR    FRMEVL          ; the filespec string
        TST.B   VALTYP(A5)
        BPL     TMERR           ; a numeric filespec: ?TM
        BSR     FREFAC          ; D2.W = length, A1 = data
        CMPI.W  #127,D2
        BHI     SNERR           ; name too long
        LEA     X68NAME,A0
        MOVE.W  D2,D0
        BEQ     X68FS2
X68FS1  MOVE.B  (A1)+,(A0)+
        SUBQ.W  #1,D0
        BNE     X68FS1
X68FS2  CLR.B   (A0)
        BRA     CHRGOT          ; prime D0 at the terminator

; LOAD -- replace the program with the text file's lines.
; Each line is assembled into BUF and stored through MAIN's
; numbered-line path (LD_PROC, flagship form).  A line not
; starting with a digit aborts with ?SN; lines stored so
; far remain.  CR/LF/CRLF all terminate (TGLINE tolerance).
LOADH   BSR     X68FSPEC
        BSR     FS_END          ; the statement must end here
        CLR.W   -(SP)           ; mode 0 = read
        PEA     X68NAME
        DC.W    $FF3D           ; _OPEN
        ADDQ.L  #6,SP
        TST.L   D0
        BPL     X68LD0
; .BAS fallback (Kyo, 2026-12-15): a LOAD name with no
; extension in its last component retries with .BAS added.
; SAVE/OPEN stay explicit.  Still missing: ?FC, program
; intact.
        LEA     X68NAME,A0
        MOVEQ   #0,D1           ; D1 = '.' seen in component
X68LDF1 MOVE.B  (A0)+,D0
        BEQ     X68LDF2
        CMPI.B  #$5C,D0         ; backslash
        BEQ     X68LDF3
        CMPI.B  #$3A,D0         ; ':'
        BEQ     X68LDF3
        CMPI.B  #$2E,D0         ; '.'
        BNE     X68LDF1
        MOVEQ   #1,D1
        BRA     X68LDF1
X68LDF3 MOVEQ   #0,D1
        BRA     X68LDF1
X68LDF2 TST.B   D1
        BNE     FCERR           ; has an extension: no retry
        LEA     X68NAME,A1
        SUBA.L  A1,A0           ; A0 = length + 1
        CMPA.L  #124,A0
        BHI     FCERR           ; no room for .BAS
        LEA     X68NAME,A0
X68LDF5 TST.B   (A0)+
        BNE     X68LDF5
        SUBQ.L  #1,A0           ; A0 = the NUL
        MOVE.B  #$2E,(A0)+
        MOVE.B  #$42,(A0)+      ; B
        MOVE.B  #$41,(A0)+      ; A
        MOVE.B  #$53,(A0)+      ; S
        CLR.B   (A0)
        CLR.W   -(SP)
        PEA     X68NAME
        DC.W    $FF3D           ; _OPEN retry
        ADDQ.L  #6,SP
        TST.L   D0
        BMI     FCERR
X68LD0  LEA     X68LDST(PC),A4  ; LOAD reader state block
        MOVE.W  D0,(A4)
        CLR.W   2(A4)
        CLR.W   4(A4)
        CLR.B   7(A4)           ; no stashed peek byte
        LEA     X68RBUF,A0
        MOVE.L  A0,8(A4)
        BSR     SCRATCH         ; NEW's core: program + vars go
X68LD1  LEA     X68LDST(PC),A4  ; STORE may clobber A4
        LEA     BUF,A1
        BSR     X68LINE         ; one line into BUF, D3=EOF flag
        TST.B   D3
        BNE     X68LD2          ; EOF at a line boundary: done
        BSR     LD_PROC         ; store it (may ?SN via LD_BAD)
        BRA     X68LD1
X68LD2  BSR     X68CLOSEA4
        CLR.B   BUF             ; park A6 on a NUL (flagship
        LEA     BUF,A6          ; LD_RTS discipline)
        RTS

; LD_PROC -- store the NUL-terminated line in BUF as a
; numbered program line (flagship verbatim, minus the
; tape-retry flag: a bad line is ?SN here).
LD_PROC MOVE.W  #$FFFF,CURLIN(A5)
        LEA     BUF,A6
        SUBA.L  #$01,A6
        BSR     CHRGET
        BEQ     X68PRTS         ; NUL or ':': a blank line
        CMPI.B  #$30,D0
        BCS     LD_BAD          ; not a digit
        CMPI.B  #$39,D0
        BHI     LD_BAD
        BSR     LINGET
        BSR     CRUNCH
        BSR     STORE
X68PRTS RTS
LD_BAD  LEA     X68LDST(PC),A4
        BSR     X68CLOSEA4      ; do not leak the handle
        BRA     SNERR

; X68LINE -- assemble one line into BUF (A1 = BUF).
; TGLINE's contract: D3.B = 0 line assembled (even empty
; or partial-final), 1 = EOF before any byte.  A line over
; BUFLEN-1 is ?SN.  Pair-tail peek with stash keeps the
; next line's first byte exact after CRLF/LFCR.
X68LINE MOVEQ   #0,D2           ; line length
        MOVEQ   #0,D3           ; "no line" flag
        BSR     X68TAKE         ; stashed peek byte?
        BEQ     X68LDSP         ; yes: dispatch it
X68LCH  BSR     X68GETB
        BEQ     X68LEOF         ; Z=1: end of file
X68LDSP CMPI.B  #$0A,D0
        BEQ     X68LTERM
        CMPI.B  #$0D,D0
        BEQ     X68LTERM
        CMPI.W  #BUFLEN-1,D2
        BGE     X68LLONG
        MOVE.B  D0,(A1)+
        ADDQ.W  #1,D2
        BRA     X68LCH
X68LLONG BSR    X68CLOSEA4
        BRA     SNERR           ; line too long
X68LTERM MOVE.B D0,D5           ; park the terminator
        BSR     X68GETB         ; eager pair-tail peek
        BEQ     X68LDONE        ; nothing follows: done
        CMPI.B  #$0A,D0
        BEQ     X68LPK
        CMPI.B  #$0D,D0
        BNE     X68LSTASH       ; a data byte: stash it
X68LPK  CMP.B   D5,D0
        BEQ     X68LSTASH       ; same terminator: genuine
                                ; empty line comes next
        BRA     X68LDONE        ; pair tail: absorbed
X68LSTASH MOVE.B D0,6(A4)
        MOVE.B  #1,7(A4)
X68LDONE CLR.B  (A1)            ; NUL-terminate
        RTS
X68LEOF TST.W   D2
        BNE     X68LDONE        ; a partial final line counts
        MOVEQ   #1,D3           ; no line at all
        CLR.B   (A1)
        RTS

; X68TAKE -- stashed peek byte: Z=1 + D0.B if one waits.
X68TAKE TST.B   7(A4)
        BEQ     X68TK0
        CLR.B   7(A4)
        MOVE.B  6(A4),D0
        MOVEQ   #0,D4           ; Z=1 (byte may itself be 0)
        RTS
X68TK0  MOVEQ   #1,D4           ; Z=0: none
        RTS

; X68GETB -- next byte from the LOAD file (buffered).
; Out: Z=0 + D0.B, or Z=1 at EOF / read error.
; Clobbers D0,D1,A0 (D2/D3/D5 are the caller's).
X68GETB MOVEQ   #0,D1
        MOVE.W  2(A4),D1
        CMP.W   4(A4),D1
        BCS     X68GB1
        MOVE.L  #4096,-(SP)     ; refill
        MOVE.L  8(A4),-(SP)
        MOVE.W  (A4),-(SP)
        DC.W    $FF3F           ; _READ
        LEA     10(SP),SP
        TST.L   D0
        BLE     X68GBEOF        ; 0 = EOF, negative = error
        MOVE.W  D0,4(A4)
        CLR.W   2(A4)
        MOVEQ   #0,D1
X68GB1  MOVEA.L 8(A4),A0
        MOVEQ   #0,D0
        MOVE.B  (A0,D1.L),D0
        ADDQ.W  #1,D1
        MOVE.W  D1,2(A4)
        MOVEQ   #1,D1
        TST.B   D1              ; Z=0: byte in D0.B
        RTS
X68GBEOF MOVEQ  #0,D1
        TST.B   D1              ; Z=1: EOF
        RTS

; X68CLOSEA4 -- close the reader block's handle (A4).
X68CLOSEA4 MOVE.W (A4),-(SP)
        DC.W    $FF3E           ; _CLOSE
        ADDQ.L  #2,SP
        RTS

; X68CLOSE -- close the SAVE handle.
X68CLOSE MOVE.W X68FH,-(SP)
        DC.W    $FF3E           ; _CLOSE
        ADDQ.L  #2,SP
        RTS

; SAVE -- write the program as LIST text, CRLF per line
; (canonical form).  MONCOUT redirects into the write
; buffer (X68OUTFH); the walk is the flagship SV_LP shape
; (LSTGO cannot be shared: it jumps to READY).
SAVEH   BSR     X68FSPEC
        BSR     FS_END
        CLR.W   -(SP)           ; attr 0
        PEA     X68NAME
        DC.W    $FF3C           ; _CREATE (truncates)
        ADDQ.L  #6,SP
        TST.L   D0
        BMI     FCERR
        MOVE.W  D0,X68FH
        MOVE.W  D0,X68OUTFH     ; MONCOUT now writes to file
        CLR.W   X68WPOS
        CLR.B   X68WERR
        MOVEA.L TXTTAB(A5),A0
X68SV1  TST.L   (A0)
        BEQ     X68SV2          ; end marker: done
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; this line's number
        MOVE.L  D1,D0
        BSR     PRTDEC
        CMPI.B  #$20,6(A0)      ; indent nuance, as LSTGO
        BEQ     X68SV3
        MOVE.B  #$20,D0
        BSR     MONCOUT
X68SV3  LEA     6(A0),A1
        BSR     LSTTXT
        BSR     CRDO            ; CRLF terminates the line
        MOVEA.L (A0),A0
        BRA     X68SV1
X68SV2  MOVEM.L D0-D2/A0-A1,-(SP)
        BSR     X68FLUSH
        MOVEM.L (SP)+,D0-D2/A0-A1
        MOVE.W  #-1,X68OUTFH    ; MONCOUT back to console
        BSR     X68CLOSE
        TST.B   X68WERR
        BNE     FCERR           ; write failed
        RTS

; --- stage 2b channel family ---
; Channels 1-3, flagship semantics: OPEN "name" FOR
; INPUT|OUTPUT|APPEND AS #n, CLOSE [#n], PRINT#/INPUT#/
; LINE INPUT#/WRITE#/EOF()/INPUT$().  Per channel: mode
; (0 closed, 1 input, 2 output; APPEND rides as output)
; plus a reader state block (handle/buffer/stash, the
; LOAD block's shape) with its own 4KB read buffer.
; FCINIT closes all (NEW/RUN/CLEAR via SCRATCH/CLEARC).
; PRINT#/WRITE# redirect MONCOUT per statement and flush
; at the end, so channels interleave safely.

; FCHRNG -- channel value D2.B to D7.W, 1-3 else ?FC.
FCHRNG  MOVEQ   #0,D7
        MOVE.B  D2,D7
        CMPI.W  #1,D7
        BCS     FCERR
        CMPI.W  #3,D7
        BHI     FCERR
        RTS

; X68CHBLK -- A4 := channel D7's reader state block,
; A2 := its mode byte.  Clobbers D0.
X68CHBLK LEA    X68CHMODE(PC),A2
        LEA     X68CHST(PC),A4
        MOVE.W  D7,D0
        SUBQ.W  #1,D0
        ADDA.W  D0,A2
        MOVE.W  D0,D1
        LSL.W   #2,D0           ; (ch-1)*12 = *4 + *8
        LSL.W   #3,D1
        ADD.W   D1,D0
        ADDA.W  D0,A4
        RTS

; X68CHSEL -- channel D7 must be open in mode D4.B else
; ?FC; A4 := its state block.  Clobbers D0,D1,A2.
X68CHSEL BSR    X68CHBLK
        CMP.B   (A2),D4
        BNE     FCERR           ; closed, or the wrong mode
        RTS

; FCHN -- parse "#n," / "n," (flagship form).  Out:
; D7.W = channel, D0 primed past the ','.
FCHN    CMPI.B  #$23,D0         ; '#'
        BNE     X68FC1
        BSR     CHRGET
X68FC1  BSR     FRMEVL
        BSR     GETBYTE
        BSR     FCHRNG
        MOVE.B  #$2C,D0         ; ',' must follow
        BRA     SYNCHR

; OPEN -- OPEN "name" FOR INPUT|OUTPUT|APPEND AS #n.
OPENH   BSR     X68FSPEC        ; name -> X68NAME, D0 primed
        CMPI.B  #FORTK,D0
        BNE     SNERR
        BSR     CHRGET
        CMPI.B  #INPTK,D0
        BEQ     X68OPIN
        CMPI.B  #$4F,D0         ; 'O': OUTPUT
        BEQ     X68OPOUT
        CMPI.B  #$41,D0         ; 'A': APPEND
        BNE     SNERR
        LEA     X68WAPP(PC),A3
        BSR     X68OPMW
        MOVEQ   #3,D4           ; append (stored as output)
        BRA     X68OPAS
X68OPOUT LEA    X68WOUT(PC),A3
        BSR     X68OPMW
        MOVEQ   #2,D4
        BRA     X68OPAS
X68OPIN MOVEQ   #1,D4
        BSR     CHRGET
X68OPAS MOVE.B  D4,X68OPMODE
        LEA     X68WAS(PC),A3   ; "AS"
        BSR     X68OPMW
        CMPI.B  #$23,D0         ; '#'
        BNE     SNERR
        BSR     CHRGET
        BSR     FRMEVL
        BSR     GETBYTE
        BSR     FCHRNG          ; D7 = channel
        BSR     CHRGOT
        BEQ     X68OPGO
        CMPI.B  #$3A,D0
        BEQ     X68OPGO
        CMPI.B  #ELSEK,D0
        BNE     SNERR
X68OPGO BSR     X68CHBLK        ; A2 mode, A4 state block
        TST.B   (A2)
        BNE     FCERR           ; already open
        MOVE.B  X68OPMODE,D4
        CMPI.B  #1,D4
        BEQ     X68OPRD
        CMPI.B  #2,D4
        BEQ     X68OPCR
        ; APPEND: open for write, seek to end; create if absent
        MOVE.W  #1,-(SP)        ; mode 1 = write
        PEA     X68NAME
        DC.W    $FF3D           ; _OPEN
        ADDQ.L  #6,SP
        TST.L   D0
        BMI     X68OPCR         ; absent: create it
        MOVE.W  D0,(A4)
        MOVE.W  #2,-(SP)        ; seek mode 2 = end
        CLR.L   -(SP)           ; offset 0
        MOVE.W  D0,-(SP)
        DC.W    $FF42           ; _SEEK
        LEA     8(SP),SP
        BRA     X68OPST
X68OPRD CLR.W   -(SP)           ; INPUT: _OPEN read
        PEA     X68NAME
        DC.W    $FF3D
        ADDQ.L  #6,SP
        TST.L   D0
        BMI     FCERR           ; no such file
        MOVE.W  D0,(A4)
        BRA     X68OPST
X68OPCR CLR.W   -(SP)           ; OUTPUT: _CREATE (truncate)
        PEA     X68NAME
        DC.W    $FF3C
        ADDQ.L  #6,SP
        TST.L   D0
        BMI     FCERR
        MOVE.W  D0,(A4)
X68OPST CLR.W   2(A4)           ; reader state fresh
        CLR.W   4(A4)
        CLR.B   7(A4)
        LEA     X68CHBUF,A0     ; this channel's read buffer
        MOVE.W  D7,D0
        SUBQ.W  #1,D0
        LSL.L   #8,D0
        LSL.L   #4,D0           ; (ch-1)*4096
        ADDA.L  D0,A0
        MOVE.L  A0,8(A4)
        MOVE.B  X68OPMODE,D4
        CMPI.B  #3,D4
        BNE     X68OPM
        MOVEQ   #2,D4           ; append rides as output
X68OPM  MOVE.B  D4,(A2)
        RTS
; X68OPMW -- match raw word at A3 (last byte high bit set)
; against input from D0 (flagship OP_MW).
X68OPMW MOVE.B  (A3),D1
        MOVE.B  D1,D2
        ANDI.B  #$7F,D2
        CMP.B   D0,D2
        BNE     SNERR
        ADDQ.L  #1,A3
        TST.B   D1
        BMI     X68OPMWD
        BSR     CHRGET
        BRA     X68OPMW
X68OPMWD BSR    CHRGET
        RTS
X68WOUT DC.B    "OUTPU",$D4
X68WAPP DC.B    "APPEN",$C4
X68WAS  DC.B    "A",$D3
        EVEN
X68OPMODE DC.B  0
        EVEN

; CLOSE -- bare closes every channel; CLOSE #n one.
; Closing a channel that is not open is not an error.
CLOSEH  TST.B   D0
        BEQ     FCINIT
        CMPI.B  #$3A,D0
        BEQ     FCINIT
        CMPI.B  #ELSEK,D0
        BEQ     FCINIT
        CMPI.B  #$23,D0
        BNE     SNERR
        BSR     CHRGET
        BSR     FRMEVL
        BSR     GETBYTE
        BSR     FCHRNG
        BSR     X68CHBLK
        TST.B   (A2)
        BEQ     X68CL1          ; not open: not an error
        CLR.B   (A2)
        BSR     X68CLOSEA4
X68CL1  BSR     CHRGOT
        BEQ     X68CL2
        CMPI.B  #$3A,D0
        BEQ     X68CL2
        CMPI.B  #ELSEK,D0
        BNE     SNERR
X68CL2  RTS

; FCINIT -- close every channel (SCRATCH/CLEARC call it:
; NEW/RUN/CLEAR close files, flagship semantics).
FCINIT  MOVEQ   #1,D7
X68FCI1 BSR     X68CHBLK
        TST.B   (A2)
        BEQ     X68FCI2
        CLR.B   (A2)
        MOVE.W  D7,-(SP)        ; _CLOSE clobbers? keep D7
        BSR     X68CLOSEA4
        MOVE.W  (SP)+,D7
X68FCI2 ADDQ.W  #1,D7
        CMPI.W  #3,D7
        BLS     X68FCI1
        RTS

; X68OUTON -- redirect MONCOUT to channel D7's handle
; (already selected output).  Parks POSX in X68POSX;
; X68OUTOFF restores it.  Clobbers D0.
X68OUTON MOVE.W (A4),X68OUTFH
        CLR.W   X68WPOS
        CLR.B   X68WERR
        MOVE.B  POSX(A5),X68POSX
        CLR.B   POSX(A5)            ; file starts at column 0
        RTS
X68POSX DC.B    0
        EVEN
; X68OUTOFF -- flush, unredirect, restore POSX, ?FC on
; write error.  Tail-branched to, RTS to the statement.
X68OUTOFF MOVEM.L D0-D2/A0-A1,-(SP)
        BSR     X68FLUSH
        MOVEM.L (SP)+,D0-D2/A0-A1
        MOVE.W  #-1,X68OUTFH
        MOVE.B  X68POSX,POSX(A5)    ; parked console column
        TST.B   X68WERR
        BNE     FCERR
        RTS

; PRINT# -- PRINT #n, items... (flagship form).
PRNDIV
PRNFH   BSR     FCHN
        MOVEQ   #2,D4
        BSR     X68CHSEL
        BSR     X68OUTON
        BSR     CHRGOT
        BSR     PRINTH
        BRA     X68OUTOFF

; WRITE# -- WRITE #n, items... (flagship walk: commas
; between, strings quoted, numbers bare, CRLF at end).
WRITEH  CMPI.B  #$23,D0
        BNE     SNERR
        BSR     FCHN
        MOVEQ   #2,D4
        BSR     X68CHSEL
        BSR     X68OUTON
        CLR.B   X68WRFLG
X68WR1  BSR     CHRGOT
        BEQ     X68WRD
        CMPI.B  #$3A,D0
        BEQ     X68WRD
        CMPI.B  #ELSEK,D0
        BEQ     X68WRD
        TST.B   X68WRFLG
        BEQ     X68WR2
        MOVE.B  #$2C,D0
        BSR     MONCOUT
X68WR2  MOVE.B  #1,X68WRFLG
        BSR     FRMEVL
        TST.B   VALTYP(A5)
        BMI     X68WRSTR
        TST.B   FACTYP(A5)
        BNE     X68WRINT
        BSR     FOUT
        BRA     X68WRFB
X68WRINT BSR    FOUT_INT
X68WRFB LEA     FBUFF(A5),A0
        CMPI.B  #$20,(A0)       ; skip the sign space
        BNE     X68WR3
        ADDQ.L  #1,A0
X68WR3  MOVE.B  (A0)+,D0
        BEQ     X68WRSEP
        BSR     MONCOUT
        BRA     X68WR3
X68WRSTR MOVE.B #$22,D0
        BSR     MONCOUT
        BSR     FREFAC
        MOVEA.L A1,A0
X68WR4  SUBQ.W  #1,D2
        BCC     X68WR5
        BRA     X68WR6
X68WR5  MOVE.B  (A0)+,D0
        BSR     MONCOUT
        BRA     X68WR4
X68WR6  MOVE.B  #$22,D0
        BSR     MONCOUT
X68WRSEP BSR    CHRGOT
        CMPI.B  #$2C,D0
        BNE     X68WR1
        BSR     CHRGET
        BRA     X68WR1
X68WRD  BSR     CRDO
        BRA     X68OUTOFF
X68WRFLG DC.B   0
        EVEN

; INPUT# -- INPUT #n, var, ... (flagship form: one line
; into FBUF, shared INLOOP with INPFLG=1).
INPDIV
INPFH   BSR     FCHN
        MOVEQ   #1,D4
        BSR     X68CHSEL
        LEA     FBUF,A1
        BSR     X68LINE
        TST.B   D3
        BNE     FCERR           ; EOF before any byte
        MOVE.B  #$2C,FBUFM1
        LEA     FBUFM1,A0
        MOVE.L  A0,INPPTR(A5)
        MOVE.B  #1,INPFLG(A5)
        BSR     CHRGOT
        BRA     INLOOP

; LINE INPUT# -- whole line into one string variable.
LINEH   CMPI.B  #INPHTK,D0
        BEQ     X68LH1
        CMPI.B  #INPTK,D0
        BNE     SNERR
X68LH1  BSR     CHRGET
        BSR     FCHN
        MOVEQ   #1,D4
        BSR     X68CHSEL
        LEA     FBUF,A1
        BSR     X68LINE
        TST.B   D3
        BNE     FCERR
        MOVE.W  D2,-(SP)
        BSR     CHRGOT
        MOVEQ   #1,D5
        BSR     PTRGET
        MOVE.W  (SP)+,D2
        TST.B   VALTYP(A5)
        BPL     TMERR
        MOVE.L  VARPNT(A5),FORPNT(A5)
        MOVE.W  D2,-(SP)
        MOVEQ   #0,D0
        MOVE.W  D2,D0
        BSR     STRINI
        MOVE.W  (SP)+,D2
        LEA     FBUF,A0
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR
        BRA     PUTSTR          ; STRINI set FAC/FACDSC (R2.12)

; EOF(n) -- -1 when input channel n has no data ready.
; Peek: stash, then buffer, then refill once.
FE_EOF  BSR     CHRGET
        BSR     CHKOPN
        BSR     FRMEVL
        BSR     CHKCLS
        BSR     GETBYTE
        BSR     FCHRNG
        MOVEQ   #1,D4
        BSR     X68CHSEL
        MOVEQ   #0,D0           ; data ready: not EOF
        TST.B   7(A4)           ; stash pending?
        BNE     X68EOFR
        MOVE.W  2(A4),D1
        CMP.W   4(A4),D1
        BCS     X68EOFR         ; buffered bytes remain
        BSR     X68GETB         ; refill; byte goes to stash
        BEQ     X68EOF1         ; Z=1: truly EOF
        MOVE.B  D0,6(A4)
        MOVE.B  #1,7(A4)
        MOVEQ   #0,D0
        BRA     X68EOFR
X68EOF1 MOVEQ   #-1,D0
X68EOFR BRA     SFLOAT32

; INPUT$(n, #ch) -- up to n bytes; EOF shortens.
; R2.12: count is a word (0-65535), bytes land directly in
; the string-space block (no FBUF staging).
FE_INPS BSR     CHRGET
        BSR     CHKOPN
        BSR     FRMEVL
        BSR     GETWORD
        MOVE.W  D2,-(SP)
        MOVE.B  #$2C,D0
        BSR     SYNCHR
        CMPI.B  #$23,D0
        BNE     SNERR
        BSR     CHRGET
        BSR     FRMEVL
        BSR     CHKCLS
        BSR     GETBYTE
        BSR     FCHRNG
        MOVEQ   #1,D4
        BSR     X68CHSEL
        MOVE.W  (SP)+,D6
        MOVEQ   #0,D0
        MOVE.W  D6,D0
        BSR     STRINI          ; block + DSCBUF/FAC/FACDSC
        MOVEA.L DSCBUF(A5),A2   ; write cursor in the block
        MOVEQ   #0,D5
X68IPS1 CMP.W   D6,D5
        BCC     X68IPS2
        BSR     X68TAKE         ; stash first
        BEQ     X68IPS3
        BSR     X68GETB
        BEQ     X68IPS2         ; EOF: return what there is
X68IPS3 MOVE.B  D0,(A2)+
        ADDQ.W  #1,D5
        BRA     X68IPS1
X68IPS2 CMP.W   D6,D5           ; EOF-short?  slide the block
        BEQ     X68IPS5         ; up by the unused tail (the
        MOVEQ   #0,D0           ; FRE accounting of the old
        MOVE.W  D6,D0           ; staged form)
        MOVEQ   #0,D1
        MOVE.W  D5,D1
        SUB.L   D1,D0           ; tail length
        MOVEA.L DSCBUF(A5),A0
        ADDA.W  D5,A0           ; copy backwards: the new
        MOVEA.L A0,A1           ; base (old + tail) overlaps
        ADDA.L  D0,A1           ; the source when tail < actual
        MOVE.W  D5,D4
        BEQ     X68IPS6
X68IPS4 MOVE.B  -(A0),-(A1)
        SUBQ.W  #1,D4
        BNE     X68IPS4
X68IPS6 MOVE.L  A1,DSCBUF(A5)   ; new block base
        ADD.L   D0,FRETOP(A5)
        MOVE.W  D5,D0           ; actual length word
        ROR.W   #8,D0
        MOVE.W  D0,DSCBUF+4(A5)
        MOVE.W  #$00FF,DSCBUF+6(A5)
        MOVE.L  DSCBUF(A5),FAC(A5)
        MOVE.L  DSCBUF+4(A5),FAC+4(A5)
X68IPS5 BRA     PUTNEW

; channel state
X68CHMODE DC.B  0,0,0
        EVEN
X68CHST DC.W    0,0,0
        DC.B    0,0
        DC.L    0
        DC.W    0,0,0
        DC.B    0,0
        DC.L    0
        DC.W    0,0,0
        DC.B    0,0
        DC.L    0
        EVEN

; FILES [pattern] -- list matching files, name + size.
; Bare FILES lists *.*.  _FILES $FF4E / _NFILES $FF4F with
; a 53-byte search buffer: [0] search attr, [21] file attr,
; [26..29] size (big-endian), [30..] packed name.  Layout
; probed 2026-12-15 (probe5.s + run68x doscall.c); note the
; Linux run68 _FILES only matches exact names and _NFILES
; is unimplemented there -- wildcard listing is Windows /
; real Human68k behaviour.  No match is ?FC.
FILESH  TST.B   D0
        BEQ     X68LS0          ; bare: default pattern
        CMPI.B  #$3A,D0
        BEQ     X68LS0
        CMPI.B  #ELSEK,D0
        BEQ     X68LS0
        BSR     X68FSPEC        ; pattern string -> X68NAME
        BSR     FS_END
        BRA     X68LS1
X68LS0  LEA     X68STAR(PC),A0
        LEA     X68NAME,A1
X68LS0A MOVE.B  (A0)+,(A1)+
        BNE     X68LS0A
X68LS1  MOVE.W  #$37,-(SP)      ; attr: r/o+hidden+sys+dir+arc
        PEA     X68NAME
        PEA     X68FILBUF
        DC.W    $FF4E           ; _FILES
        LEA     10(SP),SP
        TST.L   D0
        BMI     FCERR           ; no match
X68LS2  BSR     X68LSSHOW
        PEA     X68FILBUF
        DC.W    $FF4F           ; _NFILES
        ADDQ.L  #4,SP
        TST.L   D0
        BPL     X68LS2
        RTS
X68STAR DC.B    "*.*",0
        EVEN
; X68LSSHOW -- one FILES line: name padded to 24, then
; size decimal (or <DIR>), CRLF.
X68LSSHOW LEA   X68FILBUF+30,A0
        MOVEQ   #0,D5           ; name length counter
X68LS3  MOVE.B  (A0)+,D0
        BEQ     X68LS4
        BSR     MONCOUT
        ADDQ.W  #1,D5
        BRA     X68LS3
X68LS4  CMPI.W  #24,D5
        BCC     X68LS5
        MOVE.B  #$20,D0
        BSR     MONCOUT
        ADDQ.W  #1,D5
        BRA     X68LS4
X68LS5  MOVE.B  X68FILBUF+21,D0
        ANDI.B  #$10,D0         ; directory?
        BEQ     X68LS6
        LEA     X68DIR(PC),A0
        BSR     STROUT
        BRA     CRDO
X68LS6  MOVE.L  X68FILBUF+26,D0 ; size, big-endian long
        BSR     PRTDEC
        BRA     CRDO
X68DIR  DC.B    "<DIR>",0
        EVEN

; KILL "name" -- delete one file (_DELETE $FF41).
KILLH   BSR     X68FSPEC
        BSR     FS_END
        PEA     X68NAME
        DC.W    $FF41           ; _DELETE
        ADDQ.L  #4,SP
        TST.L   D0
        BMI     FCERR
        RTS
; FS_END -- statement must end here (NUL, ':' or ELSE).
FS_END  TST.B   D0
        BEQ     FS_ER
        CMPI.B  #$3A,D0
        BEQ     FS_ER
        CMPI.B  #ELSEK,D0
        BNE     SNERR
FS_ER   RTS
SYSTEMH BSR     FS_END          ; bare SYSTEM only
        DC.W    $FF00           ; _EXIT to Human68k

; --- stage2 state (data segment; DS in text is fine here
; because these are small and the .X data is writable) ---
; Reader state block: +0 handle.w +2 rpos.w +4 rlen.w
; +6 stash.b +7 stashflag.b +8 bufaddr.l (12 bytes).
X68LDST DC.W    0,0,0
        DC.B    0,0
        DC.L    0
        EVEN
