; Machine layer -- Human68k (.X) spike variant.
; Same contracts as 50-machine.asm (MONCOUT / MONRDKEY /
; MONPOLKEY / ISCNTC / BRKCHK + PUSHBK, CRDO / STROUT,
; PRTDEC / DIV10), console primitives on DOS F-line calls
; instead of the ACIA.  Input discipline from the EhBASIC
; unified wrapper: INMODE=0 polls _INPOUT (interactive),
; INMODE=1 serves the INBUF preload (redirect).  Ctrl-Z
; ($1A) exits via _EXIT; script EOF in MONRDKEY exits too.
; OUTTAPE redirect is dropped: SAVE is stubbed in this
; variant, so the flag is never set.
        EVEN
; MONCOUT -- output D0.B via _PUTCHAR, or into the SAVE
; write buffer when X68OUTFH >= 0 (stage2; the OUTTAPE
; redirect's DOS form).  Preserves all registers.  Write
; errors set X68WERR instead of branching (MONCOUT is
; called deep inside LIST/PRTDEC); SAVE checks it after.
MONCOUT TST.W   X68OUTFH
        BMI     X68MCO1
        MOVEM.L D0-D2/A0-A1,-(SP)
        LEA     X68WBUF,A0
        MOVEQ   #0,D1
        MOVE.W  X68WPOS,D1
        MOVE.B  D0,(A0,D1.L)
        ADDQ.W  #1,D1
        MOVE.W  D1,X68WPOS
        CMPI.W  #4096,D1
        BCS     X68MCO2
        BSR     X68FLUSH
X68MCO2 MOVEM.L (SP)+,D0-D2/A0-A1
        RTS
X68MCO1 MOVEM.L D0-D2/A0-A1,-(SP)
        ANDI.W  #$FF,D0         ; _PUTCHAR CODE is $0000-$00FF
        MOVE.W  D0,-(SP)
        DC.W    $FF02           ; _PUTCHAR
        ADDQ.L  #2,SP
        MOVEM.L (SP)+,D0-D2/A0-A1
        RTS

; X68FLUSH -- write the buffered SAVE bytes to X68OUTFH.
; Clobbers D0-D2/A0-A1 (callers save).  Sets X68WERR on a
; short or failed _WRITE; buffer resets either way.
X68FLUSH MOVEQ  #0,D2
        MOVE.W  X68WPOS,D2
        BEQ     X68FL2          ; nothing buffered
        CLR.W   X68WPOS
        MOVE.L  D2,-(SP)
        PEA     X68WBUF
        MOVE.W  X68OUTFH,-(SP)
        DC.W    $FF40           ; _WRITE
        LEA     10(SP),SP
        CMP.L   D2,D0
        BEQ     X68FL2
        MOVE.B  #1,X68WERR
X68FL2  RTS

; X68POLL -- one raw input byte if available.
; Out: Z=0 and D0.B = byte, or Z=1 and none.
; Preserves D1/A0 (BRKCHK/ISCNTC contracts clobber D0 only).
; Script EOF and interactive EOF both read as "none" here;
; MONRDKEY turns a script EOF into _EXIT (see below).
X68POLL MOVEM.L D1/A0,-(SP)
        CLR.B   X68PFLG
        MOVE.L  X68ARGQP,D1     ; stage3c: queued command-line
        CMP.L   X68ARGQL,D1     ; args feed INPUT before the
        BHS     X68PSTD         ; console / script stream
        LEA     X68ARGQ,A0
        MOVEQ   #0,D0
        MOVE.B  (A0,D1.L),D0
        ADDQ.L  #1,D1
        MOVE.L  D1,X68ARGQP
        BRA     X68PGOT
X68PSTD TST.B   INMODE
        BNE     X68PSCR
        MOVE.W  #$00FF,-(SP)    ; _INPOUT: byte if waiting, else 0
        DC.W    $FF06           ; _INPOUT
        ADDQ.L  #2,SP
        TST.L   D0
        BMI     X68PDONE        ; negative: EOF (run68x/Linux)
        ANDI.L  #$FF,D0
        BEQ     X68PDONE        ; no key waiting
        CMPI.B  #$FF,D0
        BEQ     X68PDONE        ; $FF: EOF byte (run68x/Linux)
        BRA     X68PGOT
X68PSCR MOVE.L  INPOS,D1
        CMP.L   INLEN,D1
        BHS     X68PDONE        ; script exhausted
        LEA     INBUF,A0
        MOVEQ   #0,D0
        MOVE.B  (A0,D1.L),D0
        ADDQ.L  #1,D1
        MOVE.L  D1,INPOS
X68PGOT MOVE.B  #1,X68PFLG
X68PDONE MOVEM.L (SP)+,D1/A0
        TST.B   X68PFLG         ; Z=0: byte in D0.B; Z=1: none
        RTS
X68PFLG DC.B    0
        EVEN

; MONRDKEY -- blocking input, D0.B.  Pushback first (BRKCHK
; discipline, as the ACIA version).  Ctrl-Z exits; script
; EOF exits (the redirect stream is the whole session).
MONRDKEY TST.B  PUSHBK(A5)
        BEQ     X68RD1
        MOVE.B  PUSHBK+1(A5),D0
        CLR.W   PUSHBK(A5)
        BRA     X68RD2
X68RD1  BSR     X68POLL
        BNE     X68RD2
        TST.B   INMODE
        BNE     X68EXIT         ; script EOF: session over
        BRA     X68RD1           ; interactive: keep polling
X68RD2  CMPI.B  #$1A,D0         ; Ctrl-Z: exit to Human68k
        BEQ     X68EXIT
        RTS
X68EXIT DC.W    $FF00           ; _EXIT

; MONPOLKEY -- non-blocking: Z=0 + D0.B if a byte is
; available (pushback first), Z=1 if none.  Clobbers D0,D1.
MONPOLKEY TST.B PUSHBK(A5)
        BEQ     X68POLL
        MOVE.B  PUSHBK+1(A5),D0
        CLR.W   PUSHBK(A5)
        MOVEQ   #1,D1
        TST.B   D1
        RTS

; ISCNTC -- Z=1 if no character pending, Z=0 if one is.
; A pushed-back byte counts as pending.  Clobbers D0.
; (Polls by consuming into the pushback, like BRKCHK; the
; byte is not lost -- MONRDKEY drains PUSHBK first.)
ISCNTC  TST.B   PUSHBK(A5)
        BNE     X68ISCY
        BSR     X68POLL
        BEQ     X68ISCN         ; Z=1: nothing pending
        MOVE.B  D0,PUSHBK+1(A5)
        MOVE.B  #1,PUSHBK(A5)
X68ISCY MOVEQ   #1,D0           ; Z=0: pending
        RTS
X68ISCN MOVEQ   #0,D0           ; Z=1: none
        RTS

; BRKCHK -- statement-boundary CTRL-C check.  Same discipline
; as the ACIA version: pushback occupied = head known not
; $03; else poll one byte, $03 breaks via BRKGO, anything
; else is pushed back so type-ahead survives.  Clobbers D0.
BRKCHK  TST.B   PUSHBK(A5)
        BEQ     X68BPOLL
        MOVE.B  PUSHBK+1(A5),D0
        CMPI.B  #$0D,D0         ; queued CR/LF would be absorbed
        BEQ     X68BDROP        ; by the next INLIN anyway; drop
        CMPI.B  #$0A,D0         ; it so a Ctrl-C behind it (the
        BEQ     X68BDROP        ; RUN line's own CRLF in script
        RTS                     ; mode) is not masked forever
X68BDROP CLR.W  PUSHBK(A5)
X68BPOLL BSR    X68POLL
        BEQ     X68BRTS         ; nothing waiting
        CMPI.B  #$03,D0
        BEQ     BRKGO           ; CTRL-C: break (no return)
        CMPI.B  #$0D,D0
        BEQ     X68BPOLL
        CMPI.B  #$0A,D0
        BEQ     X68BPOLL
        MOVE.B  D0,PUSHBK+1(A5)
        MOVE.B  #1,PUSHBK(A5)
X68BRTS RTS

;---------------------------------------------------------------------
; CRDO -- type a CRLF pair.  (The original's CRDO.)
; STROUT -- type the NUL-terminated string pointed to by A0.
; Clobbers A0 and D0.
;---------------------------------------------------------------------
CRDO    MOVE.B  #$0D,D0
        BSR     MONCOUT
        MOVE.B  #$0A,D0
        BSR     MONCOUT
        CLR.B   POSX(A5)            ; the original's CRDO resets the column
        RTS
STROUT  MOVE.B  (A0)+,D0
        BEQ   STROK
        BSR     MONCOUT
        BRA   STROUT
STROK   RTS

;---------------------------------------------------------------------
; PRTDEC -- print the unsigned 32-bit value in D0 in decimal,
; no leading spaces.  Uses DIV10.  Clobbers D0-D3.
;---------------------------------------------------------------------
PRTDEC  TST.L   D0
        BNE   PRTD1
        MOVE.B  #$30,D0         ; value is zero: just "0"
        BSR     MONCOUT
        RTS
PRTD1   CLR.W   D3              ; digit count
PRTLP   BSR     DIV10           ; D0 = quotient, D1 = remainder
        ADDI.B  #$30,D1
        MOVE.B  D1,-(SP)        ; stack the digit (byte push: SP -= 2)
        ADDQ.W  #1,D3
        TST.L   D0
        BNE   PRTLP
PRTPOP  MOVE.B  (SP)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D3
        BNE   PRTPOP
        RTS

; DIV10 -- D0.L unsigned / 10 -> quotient in D0.L, remainder in D1.L.
; Two-step DIVU so no 32-bit divide is needed.  Clobbers D1, D2.
DIV10   MOVE.L  D0,D1
        SWAP    D1
        ANDI.L  #$0000FFFF,D1   ; D1 = high word of value
        DIVU    #10,D1          ; D1: high=remainder, low=quot-high
        MOVE.L  D1,D2
        MOVE.W  D0,D2           ; D2 = (remainder<<16) | low word
        DIVU    #10,D2          ; D2: high=remainder(digit), low=quot-low
        MOVE.L  D1,D0
        SWAP    D0              ; D0 = quot-high << 16
        MOVE.W  D2,D0           ; D0 = full quotient
        SWAP    D2
        MOVE.L  D2,D1
        ANDI.L  #$0000FFFF,D1   ; D1 = the digit
        RTS

