; Interpreter core, part A7 -- PRINT helpers: TAB( and
; SPC( (PRTAB) and the print-position machinery.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
PRTAB   MOVE.B  D0,-(SP)        ; save the TAB( / SPC( token
        BSR     GTBYTC          ; D2.W = count, D0 = char after ')'
        MOVE.B  (SP)+,D1        ; D1.B = token again
        MOVE.W  #1,(SP)         ; (the PRINT state word is below)
        CMPI.B  #$A6,D1         ; SPC( : count is absolute
        BEQ   PRTCNT          ; SPC: D2 = count already
        MOVEQ   #0,D1           ; TAB( : spaces = count - POSX
        MOVE.B  POSX(A5),D1         ; (R2.12: the count is a word,
        CMP.W   D1,D2           ; aligned with SPACE$; POSX itself
        BCS   PRTNXT          ; stays a byte column, wrapping
        SUB.W   D1,D2           ; past 255 as it always has)
        ; fall through into PRTCNT (see PRSG2's note on BRA)
PRTCNT  TST.W   D2
        BEQ   PRTNXT
PRT1    BSR     OUTSP           ; print first, then count down:
        SUBQ.W  #1,D2           ; exactly D2 spaces (same M3
        BNE   PRT1              ; off-by-one as PRZONE's loop)
PRTNXT  BSR     CHRGOT          ; re-read the current char: D0 held
        TST.B   D0              ; it on entry, but the OUTSP space
        BEQ   PRTERM            ; loop above rewrites D0, so a bare
        CMPI.B  #$3A,D0         ; TAB(n)/SPC(n) at the end of a
        BEQ   PRTERM            ; statement used to fall into a
        BRA     PRITEM          ; phantom FRMEVL (latent M4 bug,
                                ; invisible while every TAB/SPC test
                                ; had an item after it)

; GTBYTC -- evaluate "(word)" at TXTPTR: CHRGET past the token's
; '(', a numeric expression, a word conversion (GETWORD,
; R2.12: TAB/SPC counts align with SPACE$), then
; require ')' and advance past it.  Out: D2.W = the count, D0.B =
; current char after ')'.  (The name is the byte era's.)
GTBYTC  BSR     CHRGET          ; first char of the expression
        BSR     FRMNUM
        BSR     GETWORD         ; D2.W = count; CHRGOT refresh
        CMPI.B  #$29,D0         ; ')'
        BNE     SNERR
        BRA     CHRGET          ; advance; D0 = next char; RTS via it

; GETBYTE -- convert FAC to a byte in D2.B (the original's CONINT:
; the integer must satisfy 0 <= v <= 255, else ?IQ ERROR).
; Leaves D0.B = CHRGOT's current char.  M5d: the sign is tested
; first (the original's POSINT step): without it, a value in
; (-1,0) slipped through QINT as 0 -- CHR$(-0.5) included.
GETBYTE BSR     CHKNUM          ; CONINT checks the type first
        BSR     FAC2FP          ; R2.10: convert the shadow form
        TST.B   FACSIGN(A5)
        BMI     GBERR
        BSR     QINT
        TST.B   FAC(A5)
        BNE   GBERR
        TST.B   FAC+1(A5)
        BNE   GBERR
        TST.B   FAC+2(A5)
        BNE   GBERR
        MOVE.B  FAC+3(A5),D2
        BRA     CHRGOT
GBERR   BRA     IQERR

; PRWIDTH -- the original PRINT's wrap check, simplified: if the
; FOUT string would cross column 80, CRDO first.
PRWIDTH MOVEQ   #0,D1
        LEA     FBUFF(A5),A0
PRW1    TST.B   (A0)+
        BEQ   PRW2
        ADDQ.W  #1,D1
        BRA   PRW1
PRW2    MOVEQ   #0,D0
        MOVE.B  POSX(A5),D0
        ADD.W   D1,D0
        CMPI.W  #80,D0
        BCS   PRWRTS
        BSR     CRDO
PRWRTS  RTS

;---------------------------------------------------------------------
; LIST -- list the program (or a line / range) with detokenization.
;   LIST            all lines
;   LIST n          just line n
;   LIST n- / n-m   from n (to m)
;   LIST -m         up to m
; (The original parses exactly this shape through LINGET/FNDLIN.)
; LIST always ends back at READY, as in the original.
;---------------------------------------------------------------------
LISTH   MOVEQ   #0,D6           ; start line = 0
        MOVE.L  #$0000FFFF,D7   ; end line = 65535
        TST.B   D0
        BEQ   LSTGO
        CMPI.B  #$3A,D0
        BEQ   LSTGO
        CMPI.B  #MINUTK,D0      ; '-' first?
        BEQ   LSTDASH
        CMPI.B  #$30,D0
        BCS     SNERR
        CMPI.B  #$39,D0
        BHI     SNERR
        BSR     LINGET          ; start = LINNUM
        MOVE.W  LINNUM(A5),D6
        MOVE.W  LINNUM(A5),D7       ; end = start unless a dash follows
        CMPI.B  #MINUTK,D0
        BNE   LSTTERM
LSTDASH BSR     CHRGET          ; char after '-'
        CMPI.B  #$30,D0
        BCS   LSTTERM         ; no number: end stays as preset
        CMPI.B  #$39,D0
        BHI   LSTTERM
        BSR     LINGET          ; end = LINNUM
        MOVE.W  LINNUM(A5),D7
LSTTERM TST.B   D0              ; must be at a terminator now
        BEQ   LSTGO
        CMPI.B  #$3A,D0
        BNE     SNERR
LSTGO   MOVEA.L TXTTAB(A5),A0
LSTLP   TST.L   (A0)
        BEQ   LSTDONE         ; end marker
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; this line's number
        CMP.L   D6,D1
        BCS   LSTNXT          ; below the range: skip
        CMP.L   D7,D1
        BHI   LSTDONE         ; past the range: done (sorted)
        BSR     CRDO
        MOVE.L  D1,D0
        BSR     PRTDEC          ; line number, no leading space
        CMPI.B  #$20,6(A0)      ; R2.6 closing: a body starting
        BEQ   LSTTXT0           ; with a space carries its own
        MOVE.B  #$20,D0         ; gap -- the preserved indent
        BSR     MONCOUT         ; run, exactly as typed -- so
LSTTXT0 LEA     6(A0),A1        ; the separator prints only
        BSR     LSTTXT          ; when the body does not
LSTNXT  MOVEA.L (A0),A0
        BRA   LSTLP
LSTDONE ADDQ.L  #4,SP           ; drop the FETCH return address
        BRA     READY

; LSTTXT -- print the tokenized text at (A1) up to its NUL,
; expanding tokens back to keywords via RESLST.  D5 is a
; mode mirroring CRUNCH's states, so text CRUNCH stored
; verbatim prints verbatim: 0 = normal, 1 = in a string,
; 2 = literal tail (after REM or '), 3 = in DATA, 4 = in a
; string inside DATA.  Modes 2-4 print every byte raw --
; before stage 1, a >=$80 byte there (UTF-8 in a remark or
; a DATA value) was expanded as a token, the keyword walk
; ran off the end of RESLST printing garbage, and the line
; did not survive a SAVE/LOAD round trip.  (The original
; special-cases DATA the same way, via DATAFLG in its LIST.)
; Clobbers A1, A2, D0, D3, D4, D5.

; LSTOUT -- LSTTXT's output sink (2026-12-07): the console,
; or (A3)+ when LSTBUF is set (EDIT/AUTO detokenize a line
; into BUF through the very code LIST prints with, so the
; edited text is byte-for-byte the LIST form).  A3, not A2:
; LSTKW walks RESLST in A2.  Preserves D0 like MONCOUT.
LSTOUT  TST.B   LSTBUF(A5)
        BEQ     MONCOUT
        CMPA.L  #BUF+255,A3     ; a detokenized line longer
        BCC     LSTOUX          ; than BUF truncates (the user
        MOVE.B  D0,(A3)+        ; sees the truncated text in
LSTOUX  RTS                     ; the EDIT/AUTO prefill)

LSTTXT  MOVEQ   #0,D5
LTX1    MOVE.B  (A1)+,D0
        BEQ   LTXRTS
        CMPI.B  #2,D5           ; literal tail: raw to EOL
        BEQ   LTXRAW
        CMPI.B  #1,D5           ; in a string: raw
        BEQ   LTXQ
        CMPI.B  #3,D5           ; in DATA: raw, with exits
        BEQ   LTXDAT
        CMPI.B  #4,D5           ; string in DATA: raw
        BEQ   LTXQ4
        CMPI.B  #LBLTK,D0       ; R2.6 b4: the label marker
        BEQ   LTXLBL            ; prints as '*'; its name
        CMPI.B  #$80,D0         ; follows as raw bytes
        BCC   LTXTOK          ; a token: expand it
        BSR     LSTOUT
        CMPI.B  #$22,D0
        BNE   LTX1
        MOVEQ   #1,D5           ; opening quote
        BRA   LTX1
LTXRAW  BSR     LSTOUT
        BRA   LTX1
LTXQ    BSR     LSTOUT
        CMPI.B  #$22,D0
        BNE   LTX1
        MOVEQ   #0,D5           ; closing quote
        BRA   LTX1
LTXQ4   BSR     LSTOUT
        CMPI.B  #$22,D0
        BNE   LTX1
        MOVEQ   #3,D5           ; back to DATA mode
        BRA   LTX1
LTXDAT  BSR     LSTOUT
        CMPI.B  #$3A,D0         ; ':' ends the DATA statement
        BEQ   LTXD0
        CMPI.B  #$22,D0
        BNE   LTX1
        MOVEQ   #4,D5           ; a string inside DATA
        BRA   LTX1
LTXD0   MOVEQ   #0,D5
        BRA   LTX1
LTXLBL  MOVE.B  #$2A,D0         ; R2.6 b4: '*' for the marker
        BSR   LSTOUT
        BRA   LTX1
LTXTOK  MOVE.B  D0,D4
        BSR   LSTKW
        CMPI.B  #REMTK,D4       ; REM: the tail is literal
        BEQ   LTXM2
        CMPI.B  #QUOTK,D4       ; ' : the same (CRUNCH state 2)
        BEQ   LTXM2
        CMPI.B  #DATATK,D4      ; DATA: DATA mode
        BEQ   LTXM3
        BRA   LTX1
LTXM2   MOVEQ   #2,D5
        BRA   LTX1
LTXM3   MOVEQ   #3,D5
        BRA   LTX1
LTXRTS  RTS

; LSTKW -- print the keyword whose token is in D4.B, by walking
; RESLST to the (token-$80)-th entry and typing it with the last
; character's high bit stripped.
LSTKW   LEA     RESLST(PC),A2
        MOVEQ   #0,D3
        MOVE.B  D4,D3
        SUBI.W  #$80,D3         ; entries left to skip
        BRA   LKWCHK
LKWSKP  MOVE.B  (A2)+,D0        ; skip one entry (ends on high bit)
        BPL   LKWSKP
        SUBQ.W  #1,D3
LKWCHK  TST.W   D3
        BNE   LKWSKP
LKWPR   MOVE.B  (A2)+,D0        ; print the entry
        MOVE.B  D0,D3
        ANDI.B  #$7F,D0
        BSR     LSTOUT
        TST.B   D3
        BPL   LKWPR           ; last char has the high bit set
        RTS

;---------------------------------------------------------------------
; ERROR -- print "?XX ERROR", plus " IN <line>" when executing a
; program line, and fall into READY.  The two-letter code arrives
; packed in D2.W.  The stack is reset first (the original's STKINI
; does the equivalent), so ERROR is reachable from any depth.
;---------------------------------------------------------------------
; R2.10 stage 1: the error entries are table-driven.  Each
; entry loads its ERRTAB byte offset (2*index) and branches
; to ERRCOM, which fetches the two-letter code into D2.W
; for ERROR.  Callers (BRA/BSR <name>ERR) are unchanged.
; Honest space accounting: 20*4 + 2 (entries; FCERR falls
; through into ERRCOM -- a BRA there would need displacement
; 0, which the short form cannot encode, so it would cost
; the 4 B word form) + 42 (ERRTAB) + 10 (ERRCOM) = 134 B
; against the old 124 B (19 entries here at 6 B, EXERR 4 B
; fall-through, plus FCERR's 6 B stub in 70-ext1.asm) --
; this stage COSTS +10 B; the
; pricing memo's -60..100 B estimate forgot to count the
; table and the lookup.  The point is readability (the
; whole error list in one table); the space is to be won
; back by later stages (line search, GC retirement).
; No post-error cleanup hook: nothing consumes one yet,
; so adding it would be dead code.
; FCERR (?FC ERROR) moved here from 70-ext1.asm so the
; table is complete in one place: the faithful core maps
; the original's FC class onto ?IQ in shared helpers (see
; GETADR, MID), but the original's USR mechanism literally
; starts with the vector pointing AT the FC error routine
; (m6502.asm: USRLOC initially ADR(FCERR)), and MS
; Extended raises FC for an INSTR start below 1 -- so the
; class keeps its own entry.
RGERR   MOVEQ   #0,D2           ; "RG" (RETURN WITHOUT GOSUB)
        BRA     ERRCOM
LSERR   MOVEQ   #2,D2           ; "LS" (STRING TOO LONG)
        BRA     ERRCOM
STERR   MOVEQ   #4,D2           ; "ST" (FORMULA TOO COMPLEX)
        BRA     ERRCOM
SNERR   MOVEQ   #6,D2           ; "SN"
        BRA     ERRCOM
USERR   MOVEQ   #8,D2           ; "US"
        BRA     ERRCOM
OMERR   MOVEQ   #10,D2          ; "OM"
        BRA     ERRCOM
NFERR   MOVEQ   #12,D2          ; "NF" (NEXT without FOR)
        BRA     ERRCOM
OVERR   MOVEQ   #14,D2          ; "OV" (overflow)
        BRA     ERRCOM
TMERR   MOVEQ   #16,D2          ; "TM" (type mismatch)
        BRA     ERRCOM
IQERR   MOVEQ   #18,D2          ; "IQ" (illegal quantity)
        BRA     ERRCOM
DZERR   MOVEQ   #20,D2          ; "/0" (division by zero)
        BRA     ERRCOM
ODERR   MOVEQ   #22,D2          ; "OD" (OUT OF DATA, M5b)
        BRA     ERRCOM
CNERR   MOVEQ   #24,D2          ; "CN" (CAN'T CONTINUE, M5b)
        BRA     ERRCOM
IDERR   MOVEQ   #26,D2          ; "ID" (ILLEGAL DIRECT, M5b)
        BRA     ERRCOM
DDERR   MOVEQ   #28,D2          ; "DD" (REDIM'D ARRAY, M5c)
        BRA     ERRCOM
BSERR   MOVEQ   #30,D2          ; "BS" (BAD SUBSCRIPT, M5c)
        BRA     ERRCOM
UFERR   MOVEQ   #32,D2          ; "UF" (UNDEF'D FUNCTION, M5c)
        BRA     ERRCOM
WHERR   MOVEQ   #34,D2          ; "WH" (WHILE without WEND, R2.7)
        BRA     ERRCOM
WEERR   MOVEQ   #36,D2          ; "WE" (WEND without WHILE, R2.7)
        BRA     ERRCOM
EXERR   MOVEQ   #38,D2          ; "EX" (EXIT without a loop, R2.7)
        BRA     ERRCOM
FCERR   MOVEQ   #40,D2          ; "FC"
        ; fall through into ERRCOM (see accounting above)
ERRCOM  LEA     ERRTAB(PC),A0
        MOVE.W  0(A0,D2.W),D2   ; two-letter code -> D2.W
        BRA     ERROR
ERRTAB  DC.W    $5247,$4C53,$5354,$534E,$5553,$4F4D,$4E46
        DC.W    $4F56,$544D,$4951,$2F30,$4F44,$434E,$4944
        DC.W    $4444,$4253,$5546,$5748,$5745,$4558,$4643
        ; ERRTAB order = entry order above:
        ; RG LS ST SN US OM NF OV TM IQ /0 OD CN ID DD BS UF WH WE EX FC
ERROR   LEA     STACKTOP,SP
        CLR.L   OLDTXT(A5)          ; M5b: the original's ERROR goes
                                ; through TYPERR, which JSRs STKINI:
                                ; an error disallows CONT
        PEA     TMPDSC(A5)
        MOVE.L  (SP)+,TEMPPT(A5); M5d: STKINI also frees ALL string
                                ; temporaries -- without this, an
                                ; error raised with a temp live (e.g.
                                ; SIN("A") -> ?TM) leaks a temp slot
                                ; per error until PUTNEW reports ?ST
        CLR.B   SUBFLG(A5)          ; STKINI: allow subscripts again
        MOVE.B  #$3F,D0         ; '?'
        BSR     MONCOUT
        MOVE.W  D2,D0
        LSR.W   #8,D0           ; first letter
        BSR     MONCOUT
        MOVE.W  D2,D0           ; second letter (in D0.B)
        BSR     MONCOUT
        LEA     ERRTXT(PC),A0   ; " ERROR"
        BSR     STROUT
        MOVE.W  CURLIN(A5),D0
        CMPI.W  #$FFFF,D0
        BEQ   ERRNOLN
        LEA     INTXT(PC),A0    ; " IN "
        BSR     STROUT
        MOVE.B  #$20,D0         ; the original's INPRT prints the
        BSR     MONCOUT         ; line number via LINPRT, which
        MOVEQ   #0,D0           ; leads with a space (" IN  10";
        MOVE.W  CURLIN(A5),D0       ; the golden's LIST shows the same
        BSR     PRTDEC          ; " 10" form) -- M5b correction
ERRNOLN BSR     CRDO
        BRA     READY

