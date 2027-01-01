; Interpreter core, part A3, RVM flavour -- as 44-core-a3,
; but the INIT tail hands control to RVM_BOOT (part 71)
; instead of falling into the READY loop.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
        LEA     RNDX(A5),A0         ; M5d: the RND seed.  The original's
        MOVE.L  #$CFC75200,(A0)     ; cold start copies the ROM image's
        MOVE.L  #$80000000,4(A0)    ; seed ($80,$4F,$C7,$52,$59) into
                                ; RNDX along with CHRGET -- one byte
                                ; short, so the seed's last byte is
                                ; never copied and RNDX ends in the
                                ; RAM residue (0 in the sim and in
                                ; the golden harness alike).
                                ; R2.12 image form: mantissa long
                                ; $CFC75200 (hidden bit set), then
                                ; exponent $80, extension 0, sign
                                ; 0, type 0 -- the same value.
        PEA     TMPDSC(A5)
        MOVE.L  (SP)+,TEMPPT(A5); TEMPPT -> the temp descriptor stack
        CLR.L   LASTPT(A5)          ; no temp is "last" yet (0 matches no
                                ; descriptor address)
        BSR     SCRATCH
        MOVE.W  #$FFFF,CURLIN(A5)   ; direct mode, as the original does
        MOVE.B  $80E10C,D0      ; RVMCTL (R2.8): AUTO without
        CMPI.B  #1,D0           ; VERBOSE (=1 exactly; bits 2-7
        BEQ     RVM_BOOT        ; are reserved 0) prints no
                                ; banner -- the RVM UNIT line
                                ; is the AUTO face.  Manual and
                                ; VERBOSE print the full banner
                                ; (65-banner-v; the arena line
                                ; replaces BYTES FREE, whose
                                ; figure measured the BASIC
                                ; program area the VM never
                                ; uses).
        LEA     BANNER(PC),A0
        BSR     STROUT
        BRA     RVM_BOOT        ; RVM flavour: INIT ends in the VM

;---------------------------------------------------------------------
; SCRATCH -- the work of NEW: reset the dynamic pointers and leave
; an empty program (just the 4-byte zero end-marker link).
; TXTTAB itself never changes after INIT (as in the original).
;---------------------------------------------------------------------
SCRATCH BSR     FCINIT          ; stage 2: NEW closes all file
                                ; channels ([V]: the stub's no-op)
                                ; RVM flavour: the VH_CLEAR ($8000)
                                ; and LC_CLEAR ($C000) calls of the
                                ; rd SCRATCH are OMITTED here -- in
                                ; this build the compiled bytecode
                                ; lives appended after the image and
                                ; spans both regions, and the VM
                                ; uses neither structure.  RVM_END
                                ; clears both before it falls back
                                ; to READY, so the interpreter
                                ; always restarts from a clean
                                ; hash/cache in this flavour.
                                ; (The line table needs no such
                                ; care: LT_BUILD below runs on
                                ; the empty program and writes
                                ; no LTABLE entries, only the
                                ; LTCOUNT/LTSTEP/LTVALID cells.)
        MOVE.L  #TXTTABV,TXTTAB(A5)
        MOVE.L  #TXTTABV+4,VARTAB(A5)
        MOVE.L  #TXTTABV+4,ARYTAB(A5)
        MOVE.L  #TXTTABV+4,STREND(A5)
        MOVE.L  #STRTOPV,FRETOP(A5) ; R2.6a item 3: the string-space
        MOVE.L  #STRTOPV,FRESPC(A5) ; ceiling (the PUSH/POP store
                                ; reserve sits above it)
        MOVE.L  #MEMSIZV,MEMSIZ(A5)
        MOVE.L  #TXTTABV-1,DATPTR(A5) ; M5b: READ starts before the
                                ; first line (the original's RESTOR
                                ; state); the program is empty here
        MOVE.L  #FNTABV,FNTOP(A5)   ; M5c: FN definitions die with the
        CLR.W   ARYDPT(A5)          ; variables (they live in the
                                ; variable area in the original)
        CLR.L   OLDTXT(A5)          ; M5b: NEW disallows CONT (STKINI)
        MOVEA.L #TXTTABV,A0
        CLR.L   (A0)            ; end marker: link = 0
        BSR     LT_BUILD        ; R2.10: the empty table, as in
        RTS                     ; the rd SCRATCH (clobbers
                                ; A0/A1/D0; no caller keeps them)

;---------------------------------------------------------------------
; CLEARC -- the work of CLEAR: liberate variables and arrays,
; free string space, reset the string temporaries (the original's
; STKINI part that matters in M2).
; RUNC -- what RUN does before starting a program: just CLEARC
; here (the original also points TXTPTR at TXTTAB-1; our callers
; set A6 themselves).
;---------------------------------------------------------------------
CLEARC  BSR     FCINIT          ; stage 2: CLEAR/RUN/NEW close
                                ; all file channels (the direct
                                ; part clears the table; [V] no-op)
        BSR     VH_CLEAR        ; R1-M2: same for CLEAR/RUN
        MOVE.L  MEMSIZ(A5),FRETOP(A5)
        SUB.L   #PSPRESV,FRETOP(A5) ; R2.6a item 3: stop at the
                                ; string-space ceiling
        MOVE.L  VARTAB(A5),ARYTAB(A5)
        MOVE.L  VARTAB(A5),STREND(A5)
        PEA     TMPDSC(A5)
        MOVE.L  (SP)+,TEMPPT(A5); (the original's STKINI resets
                                ; TEMPPT the same way; LASTPT is left
                                ; alone there too, and is harmless: it
                                ; can only equal a slot that PUTNEW
                                ; re-registers before any FRETMS)
        MOVE.L  #FNTABV,FNTOP(A5)   ; M5c: CLEAR kills FN definitions
        CLR.W   ARYDPT(A5)          ; too (variable area in the original)
        CLR.B   SUBFLG(A5)
        MOVE.L  #STACKTOP,FORSP(A5) ; variables are gone: FOR frames too
        MOVE.L  #STACKTOP,GOSUBSP(A5) ; ... and GOSUB frames
        MOVE.L  #PSPSTK,PSPPNT  ; R2.6 batch 3: the PUSH/POP
                                ; stack is cleared too (PSPSTK /
                                ; PSPPNT live in the EXT1 part,
                                ; which every current target has)
        MOVE.L  #PSPOOL,PSPBUMP ; R2.6a item 3: and the string
                                ; byte pool's bump pointer
        BSR     RESTOR          ; M5b: the original's CLEARC falls
                                ; into FLOAD, which JSRs RESTOR:
                                ; DATPTR := TXTTAB-1
        CLR.L   OLDTXT(A5)          ; M5b: STKINI also disallows CONT
        RTS
RUNC    BSR     CLEARC          ; word form: ext-sim-c layout puts
                                ; CLEARC 130 B back, out of .S range
                                ; (asm68k-py truncates silently;
                                ; .S audit 2026-12-07)
        BSR     LT_BUILD        ; R1-M4: (re)build the line
                                ; table for the coming run
        BSR     LBL_BUILD       ; R2.6 b4: and the label table
        RTS

;---------------------------------------------------------------------
; READY / MAIN -- type READY., read a line, and either store it
; (leading line number), execute it (direct statement), or loop.
; M8: READY. is typed ONLY at the READY entry (boot, after a
; direct command, after RUN/END/STOP, on error return) --
; storing a numbered line and blank lines fall back to MAIN
; (INLIN) with no prompt, exactly as in the original (whose
; MAIN loop re-enters below its READY print).  Through M7 the
; port reprinted READY. after every stored line instead (an
; M1-era harness-sync decision, a known deviation from CBM
; BASIC 2); Kyo had it fixed for screenshot use in M8.
;---------------------------------------------------------------------
READY   LEA     STACKTOP,SP     ; clean stack at every READY
        BTST    #0,$80E10C      ; R2.8 AUTO choke point: in AUTO
        BNE     RVM_END         ; mode every arrival at READY
                                ; (runtime ?XX errors, CTRL-C
                                ; breaks, STOP, INPUT empty-line
                                ; stops) is an abnormal stop --
                                ; normal END and load failure
                                ; exit through their own funnel
                                ; entries and never reach here.
                                ; RVM_END writes STAT=2 and exits
                                ; to the shell.  Manual mode
                                ; falls through to the READY loop.
        MOVE.W  #$FFFF,CURLIN(A5)   ; direct mode from here: INLIN's
                                ; CTRL-C check must not see the
                                ; last program line (BREAK IN
                                ; <stale> at READY, found on
                                ; hardware 2026-12-07)
        MOVE.L  #STACKTOP,FORSP(A5) ; and no FOR frames survive it
        MOVE.L  #STACKTOP,GOSUBSP(A5) ; nor GOSUB frames
                                ; (the PUSH/POP user stack is
                                ; DATA, not control state: like
                                ; variables it survives READY and
                                ; dies at CLEARC -- RUN / CLEAR /
                                ; NEW.  Resetting it here made
                                ; direct-mode PUSH and POP on
                                ; separate lines unusable; found
                                ; on hardware, 2026-11-29.)
        CLR.W   ARYDPT(A5)          ; M5c: an error or STOP can strand
        CLR.B   FNPARSE(A5)         ; the array/FN parse state mid-way;
        CLR.B   SUBFLG(A5)          ; the original's STKINI resets the
        CLR.B   DIMFLG(A5)          ; same class of flags here
        CLR.B   LSTBUF(A5)          ; 2026-12-07: LSTTXT output is
                                ; console-bound (EDIT/AUTO are
                                ; [R]-only; this keeps the cell
                                ; initialised in [V] too)
        CLR.B   OUTTAPE(A5)         ; stage 1: a stranded SAVE
                                ; redirect must not mute the
                                ; console past this READY
        LEA     RDYMSG(PC),A0
        BSR     STROUT
MAIN    BSR     INLIN           ; D0.W = line length, text in BUF
        TST.W   D0
        BEQ   MAIN            ; empty line: no prompt (original)
        MOVE.W  #$FFFF,CURLIN(A5)   ; direct mode until a number says else
        LEA     BUF,A6
        SUBA.L  #$01,A6         ; A6 = BUF-1
        BSR     CHRGET          ; D0 = first char (spaces skipped)
        BEQ   MAIN            ; line of spaces only: blank, no prompt
        CMPI.B  #$30,D0
        BCS   MDIRECT
        CMPI.B  #$39,D0
        BHI   MDIRECT
        BSR     LINGET          ; numbered line: LINNUM is set
        BSR     CRUNCH
        BSR     STORE
        BRA     MAIN          ; stored: next line, no READY.
MDIRECT BSR     CRUNCH
        BRA     FETCH           ; execute the direct line

;---------------------------------------------------------------------
; INLIN -- read one line into BUF with echo.  CR ($0D) terminates
; (CRLF is echoed); LF ($0A) terminates a nonempty line and is
; absorbed on an empty buffer (the CRLF tail / leading blank LFs),
; so CR, LF and CRLF sends all work (2026-12-11); BS ($08) / DEL ($7F) erase
; the character left of the cursor.  Returns the length in D0.W;
; BUF is NUL-terminated.  Mirrors the original TERMINAL INPUT
; routine's contract.
; 2026-12-07 cursor editing: D2.W = length, D3.W = cursor offset,
; A1 = BUF+D3.  Arrow/Home/End/Delete keys arrive as VT escape
; sequences -- CSI (ESC [ ...) in normal cursor mode, SS3 (ESC O .)
; in application cursor mode -- and both forms are accepted, so
; any VT100-style terminal (Tera Term on the real board, the sim
; console) edits the same way.  Unknown sequences are consumed
; and ignored instead of landing in the line as literal ESC/[.
INLIN   LEA     BUF,A1
        CLR.W   D2              ; character count
        CLR.W   D3              ; cursor offset
INL1    BSR     MONRDKEY        ; D0.B = character
INLDSP  CMPI.B  #$03,D0
        BEQ     INLBRK          ; CTRL-C: break (the original
                                ; breaks out of INPUT on ^C)
        CMPI.B  #$0D,D0
        BEQ     INLDON
        CMPI.B  #$0A,D0
        BNE.S   INLNLF
        TST.W   D2
        BNE     INLDON          ; LF terminates a nonempty line
        BRA.S   INL1            ; empty buffer: absorb the LF
INLNLF  CMPI.B  #$08,D0
        BEQ.S   INLBS
        CMPI.B  #$7F,D0
        BEQ.S   INLBS
        CMPI.B  #$1B,D0
        BEQ     INLESC
        CMPI.W  #BUFLEN-1,D2
        BGE.S   INL1            ; buffer full: swallow, no echo
        MOVE.B  D0,D5           ; save the character to insert
        MOVE.W  D2,D4
        SUB.W   D3,D4           ; D4 = tail length after cursor
        MOVEA.L A1,A2
        ADDA.W  D4,A2           ; A2 = one past the last char
        TST.W   D4
        BEQ.S   INLI2
INLI1   SUBQ.L  #1,A2           ; shift the tail right by one
        MOVE.B  (A2),1(A2)
        SUBQ.W  #1,D4
        BNE.S   INLI1
INLI2   MOVE.B  D5,(A1)
        ADDQ.W  #1,D2
        ADDQ.W  #1,D3
        ADDQ.L  #1,A1
        MOVE.B  D5,D0
        BSR     MONCOUT         ; echo the inserted character
        BSR     INLTAIL         ; re-echo the tail (D4 = tail)
        BSR     INLBKS          ; step back over the tail
        BRA     INL1
; BS/DEL: delete the character left of the cursor.
INLBS   TST.W   D3
        BEQ     INL1            ; nothing left of the cursor
        MOVE.W  D2,D4
        SUB.W   D3,D4           ; D4 = tail length
        MOVEA.L A1,A2
        SUBQ.L  #1,A2           ; A2 = first destination byte
        BSR.S   INLSHL          ; shift the tail left by one
        SUBQ.W  #1,D2
        SUBQ.W  #1,D3
        SUBA.L  #$01,A1
        MOVEQ   #1,D4
        BSR     INLBKS          ; step left over the deleted char
        BRA.S   INLDLE
; Delete key: delete the character at the cursor.
INLDEL  MOVE.W  D2,D4
        SUB.W   D3,D4           ; D4 = tail length
        BEQ     INL1            ; cursor at end: nothing to delete
        SUBQ.W  #1,D4           ; bytes to shift left
        MOVEA.L A1,A2
        BSR.S   INLSHL
        SUBQ.W  #1,D2
        BRA.S   INLDLE
; INLSHL -- shift D4.W bytes at A2+1 down to A2 (delete shift).
INLSHL  TST.W   D4
        BEQ.S   INLSH2
INLSH1  MOVE.B  1(A2),(A2)
        ADDQ.L  #1,A2
        SUBQ.W  #1,D4
        BNE.S   INLSH1
INLSH2  RTS
; Shared delete echo: re-echo the tail, blank the leftover last
; character, then step back to the cursor.
INLDLE  BSR.S   INLTAIL         ; D4 = tail length on return
        MOVE.B  #$20,D0
        BSR     MONCOUT
        ADDQ.W  #1,D4
        BSR.S   INLBKS
        BRA     INL1
INLLEFT TST.W   D3
        BEQ     INL1
        SUBQ.W  #1,D3
        SUBA.L  #$01,A1
        MOVEQ   #1,D4
        BSR.S   INLBKS
        BRA     INL1
INLRGHT MOVE.W  D2,D4
        SUB.W   D3,D4
        BEQ     INL1
        MOVE.B  (A1),D0
        BSR     MONCOUT         ; re-output steps the cursor right
        ADDQ.W  #1,D3
        ADDQ.L  #1,A1
        BRA     INL1
INLHOME MOVE.W  D3,D4
        BSR.S   INLBKS
        CLR.W   D3
        LEA     BUF,A1
        BRA     INL1
INLEND  BSR.S   INLTAIL         ; A2 = BUF+D2 on return
        MOVE.W  D2,D3
        MOVEA.L A2,A1
        BRA     INL1
; INLTAIL -- echo the tail (BUF+D3 .. BUF+D2-1) from A1.
; Returns D4.W = tail length, A2 = BUF+D2.  Clobbers D0, D1.
INLTAIL MOVE.W  D2,D4
        SUB.W   D3,D4
        MOVE.W  D4,D1
        MOVEA.L A1,A2
        TST.W   D1
        BEQ.S   INLT2
INLT1   MOVE.B  (A2)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D1
        BNE.S   INLT1
INLT2   RTS
; INLBKS -- echo BS D4.W times (step the terminal cursor left).
; Clobbers D0, D4.
INLBKS  TST.W   D4
        BEQ.S   INLBK2
INLBK1  MOVE.B  #$08,D0
        BSR     MONCOUT
        SUBQ.W  #1,D4
        BNE.S   INLBK1
INLBK2  RTS
; Escape sequences: ESC [ ... (CSI) or ESC O . (SS3).  A lone ESC
; followed by anything else re-dispatches that byte normally, so
; ESC then Enter still ends the line.
INLESC  BSR     MONRDKEY
        CMPI.B  #$5B,D0         ; '['
        BEQ.S   INLCSI
        CMPI.B  #$4F,D0         ; 'O'
        BEQ.S   INLSS3
        BRA     INLDSP
INLSS3  BSR     MONRDKEY
        CLR.W   D4              ; no parameter
        BRA.S   INLCSF
; CSI: parameter bytes ($30-$3F) then a final byte ($40-$7E).
; D4 = first numeric parameter (capped), D5.B = past-';' flag.
INLCSI  CLR.W   D4
        CLR.B   D5
INLCS1  BSR     MONRDKEY
        CMPI.B  #$40,D0
        BCC.S   INLCSF          ; final byte
        CMPI.B  #$30,D0
        BCS.S   INLCS1          ; intermediate/control: skip
        CMPI.B  #$39,D0
        BHI.S   INLCS2          ; ';' '?' '<' '=' '>'
        TST.B   D5
        BNE.S   INLCS1          ; later parameter: ignore digits
        CMPI.W  #100,D4
        BCC.S   INLCS1          ; cap: value already large
        MULU.W  #10,D4          ; D4 = D4*10 + digit
        SUBI.B  #$30,D0
        ANDI.W  #$000F,D0
        ADD.W   D0,D4
        BRA.S   INLCS1
INLCS2  CMPI.B  #$3B,D0         ; ';'
        BNE.S   INLCS1
        MOVE.B  #1,D5
        BRA.S   INLCS1
INLCSF  CMPI.B  #$44,D0         ; 'D' left
        BEQ     INLLEFT
        CMPI.B  #$43,D0         ; 'C' right
        BEQ     INLRGHT
        CMPI.B  #$48,D0         ; 'H' home
        BEQ     INLHOME
        CMPI.B  #$46,D0         ; 'F' end
        BEQ     INLEND
        CMPI.B  #$7E,D0         ; '~' parameterised key
        BNE     INL1            ; up/down/F-keys etc: ignore
        CMPI.W  #3,D4
        BEQ     INLDEL
        CMPI.W  #1,D4
        BEQ     INLHOME
        CMPI.W  #7,D4
        BEQ     INLHOME
        CMPI.W  #4,D4
        BEQ     INLEND
        CMPI.W  #8,D4
        BEQ     INLEND
        BRA     INL1
INLBRK  MOVE.W  CURLIN(A5),D0       ; ^C in line input: point A6 at
        CMPI.W  #$FFFF,D0       ; text-1 of the INPUT line so
        BEQ     BRKGO           ; BRKGO saves CONTMD=1 and CONT
        MOVEA.L CURLINP(A5),A6      ; re-executes the INPUT
        ADDQ.L  #5,A6           ; statement (re-prompt), as the
        BRA     BRKGO           ; original does; never returns
INLDON  LEA     BUF,A2
        ADDA.W  D2,A2
        CLR.B   (A2)            ; NUL terminator at BUF+D2
        MOVE.B  #$0D,D0
        BSR     MONCOUT
        MOVE.B  #$0A,D0
        BSR     MONCOUT
        MOVE.W  D2,D0
        RTS

;---------------------------------------------------------------------
; CHRGET / CHRGOT -- the text scanner.  A6 (TXTPTR) points at the
; last character read.  CHRGET advances and reads; CHRGOT re-reads.
; Both skip nothing else; CHRGET skips spaces.  See the header for
; the flag contract (Z=1 iff terminator: NUL or ':').
;---------------------------------------------------------------------
CHRGET  ADDQ.L  #1,A6
CHRGOT  MOVE.B  (A6),D0
        BEQ   CGDONE          ; NUL: Z=1 already
        CMPI.B  #$20,D0
        BEQ   CHRGET          ; skip spaces
        CMPI.B  #$3A,D0         ; ':' -> Z=1, else Z=0
CGDONE  RTS

;---------------------------------------------------------------------
; LINGET -- read a line number into LINNUM (0-63999).
; Entered with D0.B = current char (A6 points at it).  If it is not
; a digit, LINNUM is 0 and nothing is consumed.  On exit D0.B is
; the terminating char and A6 points at it.  Overflow is ?SN ERROR.
;---------------------------------------------------------------------
LINGET  MOVEQ   #0,D2           ; accumulator
LGN1    CMPI.B  #$30,D0
        BCS   LGDONE
        CMPI.B  #$39,D0
        BHI   LGDONE
        MOVE.L  D2,D1           ; acc = acc*10 + digit
        LSL.L   #2,D2
        ADD.L   D1,D2
        ADD.L   D2,D2
        MOVEQ   #0,D1
        MOVE.B  D0,D1
        SUBI.B  #$30,D1
        ADD.L   D1,D2
        CMPI.L  #63999,D2
        BHI     SNERR
        BSR     CHRGET
        BRA   LGN1
LGDONE  MOVE.W  D2,LINNUM(A5)
        RTS

;---------------------------------------------------------------------
; CRUNCH -- tokenize the line in BUF, in place.
; Entered with A6 pointing at the first character to crunch (for a
; numbered line: the first char after the line number; for a direct
; line: its first char).  The crunched text is written from BUF
; start; the destination never overtakes the source, because a
; keyword of length >= 1 becomes one byte and everything else is
; copied 1:1 (the original's argument).  COUNT (byte) receives the
; crunched length including the terminating NUL.  On exit A6 =
; BUF-1, ready for direct execution.
;
; Rules, mirroring the original CRUNCH:
;   - spaces are stored as-is
;   - '?' becomes the PRINT token
;   - chars '0'..';' are stored straight (digits, ':', ';')
;   - inside a string literal nothing is tokenized
;   - after a REM token only the terminating NUL matters
;   - after a DATA token, ':' re-enables tokenizing (strings in
;     DATA are still respected)
;   - keyword matching is a plain prefix match against RESLST in
;     order (so GOTO wins over GO, INPUT# over INPUT only where the
;     longer word is actually present, and FOR inside BEFORE would
;     crunch too -- the original warns about exactly this)
; State (D7): 0 normal, 1 in string, 2 after REM, 3 in DATA,
; 4 in string inside DATA, 5 line-reference zone (R2.6 batch 4:
; after GOTO/GOSUB/RUN/THEN/ELSE, a *NAME target is verbatim).
;---------------------------------------------------------------------
CRUNCH  MOVEA.L A6,A3           ; source cursor (at current char)
        LEA     BUF,A4          ; destination cursor
        MOVEQ   #0,D7           ; state = normal
        MOVE.B  #1,CRNSS(A5)        ; R2.6 b4: at a statement start
        TST.B   (A3)            ; R2.6 closing: preserve the
        BEQ   CRNL              ; blank run that followed the
                                ; line number -- label definitions
                                ; included (LBL_BUILD and the
                                ; LBLRES scan skip the run)
        LEA     BUF,A1          ; line number (N88-style
        MOVEA.L A3,A0           ; indentation).  LINGET's CHRGET
CRNIBK  CMPA.L  A1,A0           ; already skipped it; recover its
        BEQ   CRNIBN            ; length by scanning back to the
        SUBQ.L  #1,A0           ; last digit (or the buffer
        CMPI.B  #$20,(A0)       ; start, for a direct line) and
        BEQ   CRNIBK            ; emit that many spaces ahead of
        ADDQ.L  #1,A0           ; the body.  No body (the NUL at
CRNIBN  MOVE.L  A3,D0           ; A3) emits nothing, so a bare
        SUB.L   A0,D0           ; "10<spaces>" still deletes
        BEQ   CRNL
CRNIBL  MOVE.B  #$20,(A4)+
        SUBQ.L  #1,D0
        BNE   CRNIBL
CRNL    MOVE.B  (A3),D0
        BEQ     CRNEND          ; NUL: store it and finish
        TST.B   D7
        BEQ   CRNNORM
        CMPI.B  #2,D7
        BEQ   CRNSTORE        ; after REM: copy verbatim
        CMPI.B  #1,D7
        BEQ   CRNSTR
        CMPI.B  #4,D7
        BEQ   CRNSTRD
        CMPI.B  #5,D7
        BEQ   CRNREF          ; R2.6 b4: line-reference zone
        ; state 3 (DATA): copy; ':' -> normal; '"' -> string-in-DATA
        MOVE.B  D0,(A4)+
        ADDQ.L  #1,A3
        CMPI.B  #$3A,D0
        BEQ   CRND0
        CMPI.B  #$22,D0
        BNE   CRNL
        MOVEQ   #4,D7
        BRA   CRNL
CRND0   MOVEQ   #0,D7
        MOVE.B  #1,CRNSS(A5)        ; R2.6 b4: a statement follows
        BRA   CRNL
CRNSTR  MOVE.B  D0,(A4)+        ; in string: copy; '"' closes
        ADDQ.L  #1,A3
        CMPI.B  #$22,D0
        BNE   CRNL
        MOVEQ   #0,D7
        BRA   CRNL
CRNSTRD MOVE.B  D0,(A4)+        ; string in DATA: '"' closes to DATA
        ADDQ.L  #1,A3
        CMPI.B  #$22,D0
        BNE   CRNL
        MOVEQ   #3,D7
        BRA   CRNL
CRNSTORE MOVE.B D0,(A4)+
        ADDQ.L  #1,A3
        BRA   CRNL
