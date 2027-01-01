;=====================================================================
; EXT1 -- extension phase, batch 1 (EXT flavours only; this part
; is not in the faithful builds at all).  Features follow MS
; Extended BASIC (CoCo) forms and semantics, implemented from
; scratch for this port -- no Searle or MS 6809 code is used.
;
;   &H hex literals        FE_HEX (+ CRNAMP on the CRUNCH side)
;   USR                    USRFN, vector USRVEC (see below)
;   DEEK / DOKE            DEEKFN / DOKEH (16-bit, big-endian)
;   LEEK / LOKE            LEEKFN / LOKEH (32-bit, big-endian)
;   INSTR                  FE_INSTR
;   ELSE                   ELSESCAN (in the IF part) + FT_ELSE
;   SHL/SHR                FE_SHL/FE_SHR (R2.6 batch 1; the
;   32-bit ROL/ROR were retired in R2.7)
;   ROL16/ROR16  FE_ROL16/FE_ROR16 (R2.6a item 4; the 8-bit
;   forms were retired 2026-12-04)
;   HEX$ / BIN$            FE_HEXS / FE_BINS (R2.6 batch 2)
;   SPACE$                 FE_SPC (R2.6 batch 5)
;   STRING$                FE_STRG (2026-12-07)
;   FIN &H (VAL/INPUT)     FIN_HEX (R2.6 batch 5)
;   PUSH / POP             PUSHH / POPH (R2.6 batch 3)
;   SWAP                   SWAPH (R2.6 batch 4)
;   *LABEL (execution)     LBLH (R2.6 batch 4)
;   RENUM                  RENUMH (R2.6 renum)
;
; USRVEC / USRFN live in the family part build.py appends
; after this part (70b-usr-l.asm = word vector holding a
; logical address, for the faithful / Phase-1 layouts;
; 70b-usr-p.asm = long vector holding a physical address,
; for the rd family -- R2.5).  Split out for the same
; reason as GETADR: this part is shared by both families.
;=====================================================================

;---------------------------------------------------------------------
; FCERR (?FC ERROR) lives with the other error entries in
; 4C-core-a7.asm (R2.10 stage 1: table-driven entries,
; ERRTAB/ERRCOM there).  Its rationale -- USRLOC initially
; pointing AT the FC routine, INSTR start < 1 -- is recorded
; with the entry.  This part only branches to it.
;---------------------------------------------------------------------
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN

;---------------------------------------------------------------------
; UFLOAT -- FAC := the unsigned 32-bit integer in D0.L, as
; FP (VALTYP 0).  R2.10: INT2SH_U's chunk shifts build the
; canonical shadow (identical to the old mantissa staging +
; NORMALIZE, faster for small magnitudes).
;---------------------------------------------------------------------
UFLOAT  CLR.B   VALTYP(A5)
        LEA     FAC(A5),A1
        BRA     INT2SH_U

;---------------------------------------------------------------------
; (WORDVAL, the pre-R2 unsigned-word -> FAC helper, is gone:
; its only caller was DEEKFN, which since R2-M4 (D6) returns
; INT through SFLOAT32.)
;---------------------------------------------------------------------
; FE_HEX -- the &H hex literal, entered from FE_VAR with A6 at
; '&' and D0 = '&'.  '&' 'H' must follow, then 1..8 hex digits
; (uppercase A-F, like the port's uppercase-only keywords).
; The value is UNSIGNED (a deliberate departure from CoCo's
; 16-bit signed reading: addresses here run to $30000 and
; beyond, so &H30000 must be a plain positive number): the FAC
; value is the same exact number the equivalent decimal
; literal produces.  R2-M1 (D1): a value that fits signed
; int32 finishes as an INT result (SFLOAT32); above that it
; is floated exactly (UFLOAT), as before.  The exit contract
; is FIN's: A6/D0 hold the character that ended the literal.
; No digits, or a 9th digit, is ?SN ERROR.
;---------------------------------------------------------------------
FE_HEX  BSR     CHRGET          ; step past '&': D0 = next char
        CMPI.B  #$48,D0         ; 'H' must follow
        BNE     SNERR
        MOVEQ   #1,D6           ; literal form: no digits is ?SN
        BRA.S     FHX_GO
FIN_HEX BSR     CHRGET          ; step past '&': D0 = 'H'
        MOVEQ   #0,D6           ; FIN form: no digits reads as 0
FHX_GO  MOVEQ   #0,D2           ; D2.L = the accumulated value
        MOVEQ   #0,D5           ; D5.W = the digit count
FHX_LP  BSR     CHRGET          ; next character
        MOVEQ   #0,D1
        MOVE.B  D0,D1           ; classify (upper bits zeroed)
        CMPI.B  #$30,D1
        BCS.S     FHX_END         ; below '0': terminator
        CMPI.B  #$39,D1
        BLS.S     FHX_DIG         ; '0'..'9'
        CMPI.B  #$41,D1
        BCS.S     FHX_END         ; between '9' and 'A': terminator
        CMPI.B  #$46,D1
        BHI.S     FHX_END         ; above 'F': terminator
        SUBI.B  #$37,D1         ; 'A'..'F' -> 10..15
        BRA.S   FHX_ACC
FHX_DIG SUBI.B  #$30,D1         ; '0'..'9' -> 0..9
FHX_ACC ADDQ.W  #1,D5
        CMPI.W  #8,D5
        BHI     SNERR           ; a 9th digit: ?SN ERROR
        LSL.L   #4,D2
        ADD.L   D1,D2
        BRA     FHX_LP
FHX_END TST.W   D5
        BNE.S     FHX_FIN
        TST.B   D6
        BNE     SNERR           ; literal &H, no digits: ?SN ERROR
FHX_FIN MOVE.B  D0,-(SP)        ; park the terminator character
        CMPI.L  #$7FFFFFFF,D2   ; (SFLOAT32/UFLOAT clobber D0; the
        BHI.S     FHX_BIG         ; caller re-reads it via CHRGOT,
        MOVE.L  D2,D0           ; but keep FIN's exit contract)
        BSR     SFLOAT32        ; fits signed int32: an INT result
        BRA.S   FHX_X
FHX_BIG MOVE.L  D2,D0
        BSR     UFLOAT          ; > $7FFFFFFF: exact unsigned float
FHX_X   MOVE.B  (SP)+,D0
        RTS

;---------------------------------------------------------------------
; FIN_HEX -- FIN's &H (R2.6 batch 5): entered from FIN_PARSE
; with D0 = '&', A6 at '&', and 'H' verified at 1(A6), so
; VAL / INPUT / READ take hex numbers.  The digit rules are
; FE_HEX's (uppercase A-F, at most 8 digits, the same
; SFLOAT32/UFLOAT finish and FIN exit contract), with one
; deliberate difference: no digits is 0, not ?SN -- FIN's
; convention is that a non-number reads as zero (VAL("")=0),
; where a literal with no digits is a syntax error.  A 9th
; digit is ?SN, as in FE_HEX.  Lowercase is not accepted:
; '&' followed by anything but 'H' never reaches here, and
; FIN_PARSE's decimal path reads it as zero digits = 0.
;---------------------------------------------------------------------
;---------------------------------------------------------------------
; CRNAMP -- CRUNCH side of &H (entered from the EXT CRNNORM
; with D0 = '&', A3 at '&', A4 = destination).  If the next
; character is 'H', '&', 'H' and the following hex digits are
; copied VERBATIM: without this, CRUNCH's prefix matching
; would tokenize the digit run (&HDEF -> DEF token, &HEND ->
; END token) and corrupt the literal.  Anything else falls
; back to ordinary keyword matching (CRNMUST) -- '&' itself
; matches no keyword, exactly as in the faithful flavour.
;---------------------------------------------------------------------
CRNAMP  MOVE.B  1(A3),D0        ; the character after '&'
        CMPI.B  #$48,D0         ; 'H'?
        BNE     CRNMUST         ; no: ordinary keyword matching
        MOVE.B  #$26,(A4)+      ; copy '&'
        ADDQ.L  #1,A3
        MOVE.B  #$48,(A4)+      ; copy 'H'
        ADDQ.L  #1,A3
CRNHX   MOVE.B  (A3),D0         ; copy the hex digits verbatim
        CMPI.B  #$30,D0
        BCS.S     CRHX_END
        CMPI.B  #$39,D0
        BLS.S     CRHX_CP         ; '0'..'9'
        CMPI.B  #$41,D0
        BCS.S     CRHX_END
        CMPI.B  #$46,D0
        BHI.S     CRHX_END        ; not a hex digit: done
CRHX_CP MOVE.B  D0,(A4)+
        ADDQ.L  #1,A3
        BRA     CRNHX
CRHX_END BRA    CRNL             ; the terminator is reprocessed
                                ; by the main loop (state stays 0)

;---------------------------------------------------------------------
; Statement tails for the EXT FETCH dispatch.  Each loads its
; handler and joins FT_PRIME, which reproduces the dispatch's
; own contract (prime with CHRGET, JSR, continue at EXEC).
; ELSE as a statement (reached on the TRUE path of an IF, or
; standing alone) skips the rest of the line: REMH is exactly
; that handler.
;---------------------------------------------------------------------
FT_ELSE LEA     REMH(PC),A0
        BRA.S     FT_PRIME
FT_QUOT LEA     REMH(PC),A0     ; ' comment (R2.6 close-2):
        BRA.S     FT_PRIME        ; exactly REM's handler
FT_DOKE LEA     DOKEH(PC),A0
        BRA.S   FT_PRIME
FT_LOKE LEA     LOKEH(PC),A0
FT_PRIME BSR    CHRGET          ; prime the next char
        JSR     (A0)            ; handler returns here...
        BRA     EXEC            ; ...and EXEC processes the
                                ; terminator, as after a dispatch
FT_PUSH LEA     PUSHH(PC),A0
        BRA     FT_PRIME
FT_POP  LEA     POPH(PC),A0
        BRA     FT_PRIME
FT_SWAP LEA     SWAPH(PC),A0
        BRA     FT_PRIME
FT_LBL  LEA     LBLH(PC),A0
        BRA     FT_PRIME
FT_RENUM LEA    RENUMH(PC),A0
        BRA     FT_PRIME
FT_LINE LEA     LINEH(PC),A0    ; stage 2: LINE INPUT# (the
        BRA     FT_PRIME        ; handler is in the direct part)
FT_FILES LEA    FILESH(PC),A0   ; R2.6b: FILES (direct part)
        BRA     FT_PRIME
FT_KILL LEA     KILLH(PC),A0    ; R2.6b: KILL (direct part)
        BRA     FT_PRIME
FT_WRITE LEA    WRITEH(PC),A0   ; R2.6b: WRITE# (direct part)
        BRA     FT_PRIME
FT_SYSTEM LEA   SYSTEMH(PC),A0  ; R2.6b: SYSTEM (direct part)
        BRA     FT_PRIME
FT_WHILE LEA    WHILEH(PC),A0   ; R2.7: WHILE (core part)
        BRA     FT_PRIME
FT_WEND LEA     WENDH(PC),A0    ; R2.7: WEND (core part)
        BRA     FT_PRIME
FT_EXIT LEA     EXITH(PC),A0    ; R2.7: EXIT (core part)
        BRA     FT_PRIME
FT_AUTO LEA     AUTOH(PC),A0    ; 2026-12-07: AUTO (direct part)
        BRA     FT_PRIME
FT_EDIT LEA     EDITH(PC),A0    ; 2026-12-07: EDIT (direct part)
        BRA     FT_PRIME
FT_DELETE LEA   DELETEH(PC),A0  ; 2026-12-07: DELETE (direct)
        BRA     FT_PRIME

;---------------------------------------------------------------------
; Function dispatch stubs (from the EXT FE_U3): USR, DEEK and
; LEEK take the standard one-argument numeric shape (FE_UFN_T:
; CHKOPN, FRMEVL, CHKCLS, CHKNUM, then JSR (A2) -- so a string
; argument is ?TM ERROR before the handler runs).  The _T form
; (R2-M4) leaves VALTYP to the handler: DEEK/LEEK return INT
; (D6) and USR passes a type tag (D8).  INSTR has its own
; argument shape and is entered directly.
;---------------------------------------------------------------------
FE_USR  LEA     USRFN(PC),A2
        BRA     FE_UFN_T        ; R2-M4 (D8): USR passes a type tag
FE_DEEK LEA     DEEKFN(PC),A2
        BRA     FE_UFN_T        ; R2-M4 (D6): DEEK returns INT
FE_LEEK LEA     LEEKFN(PC),A2
        BRA     FE_UFN_T        ; R2-M4 (D6): LEEK returns INT
                                ; (or the exact FP above int32)

; (USRFN itself is in the family part -- see the header.)

;---------------------------------------------------------------------
; DEEKFN / LEEKFN -- the 16/32-bit peeks.  The address goes
; through GETADR (the family's address conversion and its
; range errors).  The value is assembled BYTE BY BYTE, so
; an odd address is as safe as an even one (the port's
; no-odd-access discipline holds for user addresses too -- no
; address error on the real CPU).  Big-endian, unsigned.
; R2-M4 (D6): both return INT (dispatched via FE_UFN_T, so no
; choke point clears it).  DEEK's 0..65535 always fits int32.
; LEEK's 0..4294967295 fits only up to $7FFFFFFF; above that
; the result is the exact FP (this port's FP holds it exactly)
; -- the one place D6's "returns INT" meets the signed width.
;---------------------------------------------------------------------
DEEKFN  BSR     GETADR          ; A0 = physical address
        MOVEQ   #0,D0
        MOVE.B  (A0),D0         ; high byte
        LSL.W   #8,D0
        MOVE.B  1(A0),D0        ; low byte (D0.L high word is 0)
        BRA     SFLOAT32        ; R2-M4 (D6): INT result
LEEKFN  BSR     GETADR
        MOVEQ   #0,D0
        MOVE.B  (A0),D0
        LSL.L   #8,D0
        MOVE.B  1(A0),D0
        LSL.L   #8,D0
        MOVE.B  2(A0),D0
        LSL.L   #8,D0
        MOVE.B  3(A0),D0        ; big-endian long, byte-assembled
        CMPI.L  #$7FFFFFFF,D0
        BHI.S     LEEK_BIG
        BRA     SFLOAT32        ; fits int32: INT result (D6)
LEEK_BIG BRA    UFLOAT          ; > $7FFFFFFF: the exact FP

;---------------------------------------------------------------------
; GETWORD -- convert FAC to a word in D2.W (GETBYTE's mirror:
; the integer must satisfy 0 <= v <= 65535, else ?IQ ERROR).
; Leaves D0.B = CHRGOT's current char, as GETBYTE does.
;---------------------------------------------------------------------
GETWORD BSR     CHKNUM
        BSR     FAC2FP          ; R2.10: convert the shadow form
        TST.B   FACSIGN(A5)
        BMI.S     GWERR
        BSR     QINT
        TST.B   FAC(A5)
        BNE.S     GWERR
        TST.B   FAC+1(A5)
        BNE.S     GWERR
        MOVEQ   #0,D2
        MOVE.B  FAC+2(A5),D2        ; high byte
        LSL.W   #8,D2
        MOVE.B  FAC+3(A5),D2        ; low byte
        BRA     CHRGOT
GWERR   BRA     IQERR

;---------------------------------------------------------------------
; DOKEH / LOKEH -- the 16/32-bit pokes, POKEH's exact shape:
; FRMNUM, GETADR (the family address mapping), comma, FRMNUM,
; range-checked conversion, byte-wise big-endian store (odd
; addresses safe).  DOKE's value must be 0..65535 (GETWORD);
; LOKE's must satisfy 0 <= v < 2^32: negative or exponent
; above 160 is ?IQ ERROR, and QINT then leaves the exact
; 32-bit value in FAC+0..FAC+3.
;---------------------------------------------------------------------
DOKEH   BSR     FRMNUM          ; address -> FAC
        BSR     GETADR          ; A0 = physical address
        MOVE.L  A0,-(SP)        ; (FRMNUM below clobbers A0)
        MOVE.B  #$2C,D0         ; ','
        BSR     SYNCHR
        BSR     FRMNUM          ; value -> FAC
        BSR     GETWORD         ; D2.W = the word (0..65535)
        MOVEA.L (SP)+,A0
        MOVE.W  D2,D0
        LSR.W   #8,D0
        MOVE.B  D0,(A0)         ; high byte first (big-endian)
        MOVE.B  D2,1(A0)        ; low byte
        RTS
LOKEH   BSR     FRMNUM          ; address -> FAC
        BSR     GETADR          ; A0 = physical address
        MOVE.L  A0,-(SP)
        MOVE.B  #$2C,D0         ; ','
        BSR     SYNCHR
        BSR     FRMNUM          ; value -> FAC (FRMNUM type-checks)
        BSR     FAC2FP          ; R2.10: convert the shadow form
        TST.B   FACSIGN(A5)
        BMI     IQERR           ; negative: ?IQ ERROR
        CMPI.B  #$A0,FAC+4(A5)
        BHI     IQERR           ; exponent > 160: value >= 2^32
        BSR     QINT            ; FAC+0..FAC+3 = the 32-bit value
        MOVEA.L (SP)+,A0        ; (QINT preserves A0; the parked
                                ; copy is popped for symmetry)
        MOVE.B  FAC(A5),(A0)
        MOVE.B  FAC+1(A5),1(A0)
        MOVE.B  FAC+2(A5),2(A0)
        MOVE.B  FAC+3(A5),3(A0)     ; big-endian, byte by byte
        RTS

;---------------------------------------------------------------------
; FE_INSTR -- INSTR([start,] target$, seek$) (MS Extended):
; the 1-based position of the first occurrence of seek$ in
; target$ at or after start, or 0 when there is none.  An
; empty seek$ matches at start itself; a start beyond the
; target's length finds nothing (0).  A start below 1 is ?FC
; ERROR (the MS Extended ruling); a start over 65535 is ?IQ
; (R2.12: the word-length ceiling; a fraction truncates).
; Argument parsing follows FE_MID's pattern (values parked on
; the stack across nested evaluations; the target descriptor
; address rides in STRNG1 afterwards).  The search reads both
; descriptors directly -- no allocation happens during it --
; and the two argument temps are freed afterwards, seek first
; (it is the most recent temp), target second, before the
; numeric result is set up with GIVAYF.
;---------------------------------------------------------------------
FE_INSTR BSR    CHRGET          ; step past the INSTR token
        MOVE.L  #1,-(SP)        ; start position (default 1)
        BSR     CHKOPN
        BSR     FRMEVL          ; first argument
        TST.B   VALTYP(A5)
        BMI.S     INS_T1          ; string: it is the target
        BSR     FAC2FP          ; numeric: the start position,
        CLR.B   FACOV(A5)           ; truncated (no extension
        BSR     FAC2INT         ; rounding: AYINT's discipline
        MOVE.L  FACINT(A5),D0       ; at word width, R2.12)
        CMPI.L  #1,D0
        BLT     FCERR           ; start < 1: ?FC ERROR
        CMPI.L  #65535,D0
        BHI     IQERR           ; start over the ceiling: ?IQ
        MOVE.L  D0,(SP)         ; replace the parked default
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMEVL          ; the target string
INS_T1  BSR     CHKSTR          ; ?TM ERROR if it is numeric
        MOVE.L  FACDSC(A5),-(SP)    ; park the target descriptor addr
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMEVL          ; the seek string
        BSR     CHKSTR
        BSR     CHKCLS
        MOVE.L  (SP)+,STRNG1(A5)    ; target descriptor address
        MOVE.L  (SP)+,D3        ; D3.W = start position (>= 1)
        MOVEA.L FACDSC(A5),A2       ; seek descriptor
        MOVEQ   #0,D6
        MOVE.W  4(A2),D6        ; D6.W = seek length word
        ROR.W   #8,D6
        MOVEA.L (A2),A1         ; A1 = seek data
        MOVEA.L STRNG1(A5),A0
        MOVEQ   #0,D7
        MOVE.W  4(A0),D7        ; D7.W = target length word
        ROR.W   #8,D7
        MOVEA.L (A0),A0         ; A0 = target data
        MOVEQ   #0,D4           ; D4.W = result (0 = not found)
        TST.W   D7
        BEQ.S     INS_FREE        ; empty target: 0
        CMP.W   D7,D3
        BHI.S     INS_FREE        ; start beyond the target: 0
        TST.W   D6
        BEQ.S     INS_HIT0        ; empty seek: matches at start
        CMP.W   D6,D7
        BCS.S     INS_FREE        ; seek longer than target: 0
        MOVE.W  D7,D2
        SUB.W   D6,D2           ; D2.W = last possible offset
                                ; (unsigned: the signed BMI test
                                ; broke past 32767, R2.12)
        MOVE.W  D3,D1
        SUBQ.W  #1,D1           ; D1.W = current offset (0-based)
        MOVEA.L A0,A2           ; A2 = target cursor (pointer
        ADDA.W  D1,A2           ; form: a word index sign-extends
                                ; past 32767, R2.12)
INS_OL  CMP.W   D2,D1
        BHI.S     INS_FREE        ; past the last offset: 0
        MOVEA.L A2,A3           ; inner cursors
        MOVEA.L A1,A4
        MOVE.W  D6,D5           ; seek bytes left
INS_IL  TST.W   D5
        BEQ.S     INS_HIT         ; all seek bytes matched
        MOVE.B  (A3)+,D3        ; (D3 is dead once the empty-seek
        CMP.B   (A4)+,D3        ; check above has passed)
        BNE.S     INS_NX
        SUBQ.W  #1,D5
        BRA     INS_IL
INS_NX  ADDQ.W  #1,D1
        ADDQ.L  #1,A2
        BRA     INS_OL
INS_HIT MOVE.W  D1,D4
        ADDQ.W  #1,D4           ; result = offset + 1 (1-based)
        BRA.S   INS_FREE
INS_HIT0 MOVE.W D3,D4           ; empty seek: result = start
INS_FREE BSR    FREFAC          ; free the seek temp (the most
                                ; recent one), then the target's
        MOVEA.L STRNG1(A5),A0
        BSR     FRETMP          ; (a non-temp frees as a no-op)
        MOVEQ   #0,D0
        MOVE.W  D4,D0
        BRA     SFLOAT32        ; result -> FAC, INT (R2.12: the
                                ; position reaches 65535)

;---------------------------------------------------------------------
; FE_SHL / FE_SHR -- the R2.6 batch-1 shift functions,
; F(value, count) on 32-bit patterns (the batch-1 rotates
; ROL/ROR were retired in R2.7; ROL16/ROR16 below stay).
; SHR is LOGICAL (zeros enter; Kyo's ruling, 2026-11-28).
; The count is
; masked to 5 bits (count mod 32; a negative count masks the
; same way, no error).  The value is taken as a 32-bit
; pattern: an INT argument passes through as its FACINT
; bits; an FP argument goes through QINT after the >= 2^32
; exponent check (so an FP argument must be an integer-
; valued number in (-2^32, 2^32), else ?IQ ERROR).  The
; result is always INT (SFLOAT32).  Argument parsing
; follows FE_INSTR's pattern (the value parked on the
; stack across the count's evaluation; an error mid-parse
; unwinds through the error entry, which resets SP).
;---------------------------------------------------------------------
FE_SHL  BSR.S     FE_SHARGS
        LSL.L   D6,D5
        BRA.S     FE_SHRES
FE_SHR  BSR.S     FE_SHARGS
        LSR.L   D6,D5
        BRA.S     FE_SHRES
; (FE_ROL / FE_ROR, the 32-bit rotates, were retired in
; R2.7: zero consumers, and the width forms below cover
; the BSD-sum need.  SHL/SHR stay.)

;---------------------------------------------------------------------
; FE_ROL16 / FE_ROR16 -- the width forms (R2.6a item 4;
; Kyo's ruling: width-specific functions, the 32-bit ROL/ROR
; above stay).  Same argument path as batch 1 (FE_SHARGS:
; the value as a 32-bit pattern, the count masked mod 32),
; then the batch-1 semantics at the narrower width: the
; value is masked to the width, the count is taken mod the
; width (a further AND, exact because 16 divides 32), the
; rotate runs in the low word, and the result is the
; zero-extended INT via FE_SHRES -- never negative, unlike
; the 32-bit forms whose top bit can set.  (The 8-bit forms
; ROL8/ROR8 were retired 2026-12-04, diet ledger B1.)
;---------------------------------------------------------------------
FE_ROL16 BSR.S    FE_SHARGS
        ANDI.L  #$0000FFFF,D5   ; value masked to 16 bits
        ANDI.L  #$0000000F,D6   ; count mod 16
        ROL.W   D6,D5
        BRA.S     FE_SHRES
FE_ROR16 BSR.S    FE_SHARGS
        ANDI.L  #$0000FFFF,D5
        ANDI.L  #$0000000F,D6
        ROR.W   D6,D5
                                ; (falls through)
FE_SHRES MOVE.L D5,D0
        BRA     SFLOAT32        ; INT result

FE_SHARGS BSR   CHRGET          ; step past the function token
        BSR     CHKOPN
        BSR     FRMEVL          ; the value
        TST.B   VALTYP(A5)
        BMI     TMERR           ; a string value: ?TM ERROR
        BSR.S     FE_SH32         ; D5 = its 32-bit pattern
        MOVE.L  D5,-(SP)        ; park it across the count
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMEVL          ; the count
        TST.B   VALTYP(A5)
        BMI     TMERR           ; a string count: ?TM ERROR
        BSR.S     FE_SH32         ; D5 = the count pattern
        MOVE.L  D5,D6
        ANDI.L  #$0000001F,D6   ; count mod 32
        BSR     CHKCLS
        MOVE.L  (SP)+,D5        ; the value pattern
        RTS

; FE_SH32 -- FAC (numeric) to its 32-bit pattern in D5.
FE_SH32 BSR     FAC2I           ; R2.10: derive FACINT if code 2
        BEQ.S     SH32_FP
        MOVE.L  FACINT(A5),D5       ; INT: FACINT IS the pattern
        RTS
SH32_FP CMPI.B  #$A1,FAC+4(A5)        ; FP: exponent 161+ is >= 2^32
        BCC     IQERR
        BSR     QINT            ; two's-complement integer into
                                ; FAC+0..FAC+3 (negatives too)
        MOVE.B  FAC(A5),D5        ; byte-assembled (odd-safe),
        LSL.L   #8,D5           ; as in GETADR
        MOVE.B  FAC+1(A5),D5
        LSL.L   #8,D5
        MOVE.B  FAC+2(A5),D5
        LSL.L   #8,D5
        MOVE.B  FAC+3(A5),D5
        RTS

;---------------------------------------------------------------------
; FE_HEXS / FE_BINS -- HEX$(x) / BIN$(x) (R2.6 batch 2): the
; argument's 32-bit pattern (FE_SH32, the batch-1 converter,
; so the argument rules are the shift family's: an INT is
; its bits, an FP must be integer-valued in (-2^32, 2^32),
; a string is ?TM) written as digit text with no leading
; zeros -- a zero value is "0".  HEX$ is 1-8 digits, BIN$
; 1-32.  The full-width digits are built in a stack
; scratch, compacted to the front, and the result staged
; like CHR$ (GETSPA + DSCBUF + PUTNEW).
;---------------------------------------------------------------------
FE_HEXS BSR     FE_HXARGS       ; D5 = the argument's pattern
        MOVEQ   #0,D7           ; mode 0 = hex
        BRA.S     FE_HXB
FE_BINS BSR     FE_HXARGS       ; D5 = the argument's pattern
        MOVEQ   #1,D7           ; mode 1 = binary
FE_HXB  SUBA.W  #40,SP          ; digit scratch (32 max + slack)
        MOVEA.L SP,A2           ; build cursor
        TST.B   D7
        BNE.S     HX_BIN
        MOVEQ   #8,D4           ; 8 nibbles
HX_HL   ROL.L   #4,D5           ; next nibble into the low 4
        MOVE.B  D5,D0           ; (8 turns restore D5)
        ANDI.B  #$0F,D0
        CMPI.B  #9,D0
        BLS.S     HX_D9
        ADDI.B  #'A'-10,D0
        BRA.S     HX_ST
HX_D9   ADDI.B  #'0',D0
HX_ST   MOVE.B  D0,(A2)+
        SUBQ.B  #1,D4
        BNE     HX_HL
        MOVEQ   #8,D6           ; total width
        BRA.S     HX_TRIM
HX_BIN  MOVEQ   #32,D4          ; 32 bits
HX_BL   ROL.L   #1,D5           ; next bit into bit 0 (and C)
        MOVE.B  D5,D0
        ANDI.B  #$01,D0
        ADDI.B  #'0',D0
        MOVE.B  D0,(A2)+
        SUBQ.B  #1,D4
        BNE     HX_BL
        MOVEQ   #32,D6          ; total width
HX_TRIM MOVEA.L SP,A1           ; strip leading zeros, but
        MOVE.W  D6,D4           ; keep at least one digit
HX_TL   CMPI.W  #1,D4
        BLS.S     HX_CP
        CMPI.B  #'0',(A1)
        BNE.S     HX_CP
        ADDQ.W  #1,A1
        SUBQ.W  #1,D4
        BRA     HX_TL
HX_CP   MOVEA.L SP,A2           ; compact to the scratch base
        MOVE.W  D4,D6           ; D6 = the final length
HX_CL   MOVE.B  (A1)+,(A2)+
        SUBQ.W  #1,D4
        BNE     HX_CL
        MOVE.B  D6,DSCBUF+4(A5)     ; stage the length now (DSCBUF
        CLR.B   DSCBUF+5(A5)        ; is ZP memory: GC-safe)
        MOVEQ   #0,D0
        MOVE.W  D6,D0
        BSR     GETSPA          ; FRESPC = the data address
        MOVEA.L FRESPC(A5),A0
        MOVE.L  FRESPC(A5),DSCBUF(A5)   ; descriptor: pointer + length
        MOVEA.L SP,A1
        MOVEQ   #0,D4
        MOVE.B  DSCBUF+4(A5),D4
HX_PL   MOVE.B  (A1)+,(A0)+     ; copy the digits out
        SUBQ.W  #1,D4
        BNE     HX_PL
        ADDA.W  #40,SP
        BRA     PUTNEW          ; push it as a temp; RTS via it

; FE_HXARGS -- the shared HEX$/BIN$ argument: '(' value ')'
; with the batch-1 pattern conversion.  Out: D5 = pattern.
FE_HXARGS BSR   CHRGET          ; step past the function token
        BSR     CHKOPN
        BSR     FRMEVL          ; the value
        TST.B   VALTYP(A5)
        BMI     TMERR           ; a string value: ?TM ERROR
        BSR     FE_SH32         ; D5 = its 32-bit pattern
        BSR     CHKCLS
        RTS

;---------------------------------------------------------------------
; FE_MKI / FE_CVI / FE_MKF / FE_CVF -- the binary pack family
; (stage 2).  MKI$(i) is the argument's 32-bit pattern as a
; 4-byte big-endian string (the DOKE/LOKE byte order); CVI is
; its inverse.  MKF$(x) is the value in the machine's packed
; FP form -- ST_FAC's 5 bytes, the format BCOMP.BAS packs by
; arithmetic in *PKV; CVF is its inverse (LD_FAC).  An INT
; argument to MKF$ materialises its exact FP shadow first
; (R2.10 FAC2FP), so ST_FAC packs either flavour.  String
; results are staged like CHR$ / HEX$ (GETSPA + DSCBUF +
; PUTNEW); the bytes are built in a stack scratch first, so
; a GC inside GETSPA cannot move them.
;---------------------------------------------------------------------
FE_MKI  BSR     FE_HXARGS       ; D5 = the argument's pattern
        SUBA.W  #8,SP           ; byte scratch
        MOVE.L  D5,(SP)         ; a big-endian long store IS the
                                ; MKI$ byte order
        MOVEQ   #4,D6           ; length 4
        BRA.S   FE_MKSTR        ; stage the string from (SP)
FE_MKF  BSR     CHRGET          ; step past the MKF$ token
        BSR     CHKOPN
        BSR     FRMEVL          ; the value
        TST.B   VALTYP(A5)
        BMI     TMERR           ; a string value: ?TM ERROR
        BSR     CHKCLS
        BSR     FAC2FP          ; R2.10: a valid shadow to pack
        SUBA.W  #8,SP           ; byte scratch
        TST.B   FAC+4(A5)             ; exponent 0 = zero (either
        BEQ.S   MKF_Z           ; flavour): the packed form is
        MOVEA.L SP,A0           ; five zero bytes, but ST_FAC
        BSR     ST_FAC          ; would leak a stale mantissa,
        BRA.S   MKF_S           ; so zero takes its own path
MKF_Z   CLR.L   (SP)
        CLR.B   4(SP)
MKF_S   MOVEQ   #5,D6           ; length 5
        ; fall through into FE_MKSTR (a BRA to the next
        ; instruction is mis-encoded by asm68k-py)
FE_MKSTR MOVE.B D6,DSCBUF+4(A5)     ; stage the length now (DSCBUF
        CLR.B   DSCBUF+5(A5)        ; is ZP memory: GC-safe)
        MOVEQ   #0,D0
        MOVE.W  D6,D0
        BSR     GETSPA          ; FRESPC = the data address
        MOVE.L  FRESPC(A5),DSCBUF(A5)   ; descriptor: pointer + length
        MOVEA.L FRESPC(A5),A0
        MOVEA.L SP,A1
        MOVE.W  D6,D4
MKF_CP  MOVE.B  (A1)+,(A0)+     ; copy the packed bytes out
        SUBQ.W  #1,D4
        BNE     MKF_CP
        ADDA.W  #8,SP
        BRA     PUTNEW          ; push it as a temp; RTS via it
FE_CVI  BSR     CHRGET          ; step past the CVI token
        BSR     CHKOPN
        BSR     FRMEVL          ; the string
        BSR     CHKCLS
        BSR     CHKSTR          ; ?TM ERROR on a numeric argument
        BSR     FREFAC          ; D2.W = length, A1 = data (the
                                ; bytes outlive the free, ASCFN's
                                ; pattern: read them before any
                                ; allocation)
        CMPI.W  #4,D2
        BCS     FCERR           ; shorter than 4 bytes: ?FC ERROR
        MOVEQ   #0,D5           ; assemble big-endian
        MOVE.B  (A1)+,D5
        LSL.L   #8,D5
        MOVE.B  (A1)+,D5
        LSL.L   #8,D5
        MOVE.B  (A1)+,D5
        LSL.L   #8,D5
        MOVE.B  (A1)+,D5
        MOVE.L  D5,D0
        BRA     SFLOAT32        ; INT result (VALTYP := 1)
FE_CVF  BSR     CHRGET          ; step past the CVF token
        BSR     CHKOPN
        BSR     FRMEVL          ; the string
        BSR     CHKCLS
        BSR     CHKSTR          ; ?TM ERROR on a numeric argument
        BSR     FREFAC          ; D2.W = length, A1 = data
        CMPI.W  #5,D2
        BCS     FCERR           ; shorter than 5 bytes: ?FC ERROR
        MOVEA.L A1,A0
        BSR     LD_FAC          ; unpack into FAC (VALTYP := 0)
        RTS

;---------------------------------------------------------------------
; FE_SPC -- SPACE$(n) (R2.6 batch 5): a string of n spaces.
; The count truncates toward zero (the string-function
; family's conversion).  A negative count is ?FC ERROR (the
; MS ruling); a count over 65535 is ?LS ERROR (R2.12: the
; word-length ceiling; a magnitude past int32 is ?IQ, as
; AYINT ruled before).  The result is staged like CHR$ /
; HEX$ (GETSPA + DSCBUF + PUTNEW).
;---------------------------------------------------------------------
FE_SPC  BSR     CHRGET          ; step past the SPACE$ token
        BSR.S     SPC_CNT         ; parse the count into D6
        BSR     CHKCLS
        MOVE.B  #$20,D7         ; fill byte: space
        BRA.S     SPC_GO

; SPC_CNT -- the shared SPACE$/STRING$ count parse:
; '(' expr -> D6.L (signed long, truncated).  A string
; count is ?TM ERROR.  The range ruling itself (?FC / ?LS)
; sits in SPC_GO, after STRING$'s fill argument, as before.
SPC_CNT BSR     CHKOPN
        BSR     FRMEVL          ; the count
        TST.B   VALTYP(A5)
        BMI     TMERR           ; a string count: ?TM ERROR
        BSR     FAC2FP          ; materialise, then truncate:
        CLR.B   FACOV(A5)           ; no extension rounding
        BSR     FAC2INT         ; (?IQ past int32, as AYINT)
        MOVE.L  FACINT(A5),D6       ; D6.L = the count (signed)
        RTS

;---------------------------------------------------------------------
; FE_STRG -- STRING$(n, code|string) (2026-12-07): n copies
; of one byte.  The second argument is a character code
; (AYINT word, low byte used; negative is ?FC) or a string
; whose first byte is the fill (empty string is ?FC).  The
; count rules match SPACE$ (negative ?FC, over 65535 ?LS);
; both share the SPC_GO fill tail with the fill byte in D7.
;---------------------------------------------------------------------
FE_STRG BSR     CHRGET          ; step past the STRING$ token
        BSR     SPC_CNT         ; parse the count into D6
        MOVE.L  D6,-(SP)        ; park it across the fill eval
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMEVL          ; the fill argument
        TST.B   VALTYP(A5)
        BMI.S     STRG_S          ; a string: first byte is fill
        BSR     AYINT
        MOVEQ   #0,D0           ; the code word is in FAC+2/FAC+3
        MOVE.B  FAC+2(A5),D0        ; after AYINT (QINT does not
        LSL.W   #8,D0           ; maintain FACINT -- ASC("=")
        MOVE.B  FAC+3(A5),D0        ; exposed that, 2026-12-07)
        TST.W   D0
        BMI     FCERR           ; negative code: ?FC ERROR
        MOVE.B  D0,D7           ; fill byte (low byte of code)
        BRA.S     STRG_G
STRG_S  TST.W   FAC+4(A5)           ; the FAC image's length word
        BEQ     IQERR           ; empty string: ?IQ ERROR (the
                                ; ASC("") ruling; the compiled
                                ; form reaches it through ASC)
        MOVEA.L FAC(A5),A1          ; the data (FAC image, R2.12)
        MOVE.B  (A1),D7         ; fill byte: first character
STRG_G  BSR     CHKCLS
        MOVE.L  (SP)+,D6        ; the count back
SPC_GO  TST.L   D6
        BMI     FCERR           ; negative: ?FC ERROR
        CMPI.L  #65535,D6
        BHI     LSERR           ; over 65535: ?LS ERROR
        MOVE.B  D6,DSCBUF+4(A5)     ; stage the length word
        MOVE.W  D6,D0           ; (ZP: GC-safe)
        LSR.W   #8,D0
        MOVE.B  D0,DSCBUF+5(A5)
        MOVE.B  D7,DSCBUF+6(A5)     ; stage the fill byte too: GETSPA
                                ; may run the GC, which clobbers
                                ; D7 (STRING$ find, 2026-12-07;
                                ; +6 is the pad byte PUTNEW
                                ; normalises away, R2.12)
        MOVEQ   #0,D0
        MOVE.W  D6,D0
        BSR     GETSPA          ; FRESPC = the data address
        MOVE.L  FRESPC(A5),DSCBUF(A5)   ; descriptor: pointer + length
        MOVE.B  DSCBUF+6(A5),D7     ; the fill byte back
        MOVEA.L FRESPC(A5),A0
        MOVE.W  D6,D0
        BEQ.S     SPC_DONE        ; zero: nothing to fill
SPC_FL  MOVE.B  D7,(A0)+
        SUBQ.W  #1,D0
        BNE     SPC_FL
SPC_DONE BRA    PUTNEW          ; push it as a temp; RTS via it

;---------------------------------------------------------------------
; FE_VPTR -- VARPTR(var) (R2.6 batch 6, token $DF).
; Form ruling (Kyo, 2026-11-29, option A): the DESCRIPTOR form,
; the same as GW-BASIC's VARPTR and EhBASIC's LAB_VARPTR (and
; Hu-BASIC's, whose manual Kyo produced the same day): the
; result is VARPNT, the address of the variable's 8-byte slot
; field -- for a string variable that field IS the descriptor
; (data pointer long at +0, length byte at +4), so the data
; address is LEEK(VARPTR(A$)) and the length is
; PEEK(VARPTR(A$)+4).  For an array element, VARPNT is the
; element's value field, exactly as PTRGET leaves it.
;
; The argument is a variable REFERENCE, not an expression:
; PTRGET parses the name and any subscript itself.  Create
; mode (D5 <> 0), like LET: VARPTR's whole use is "give me
; the address I may POKE", and no-create would point VARPNT
; at the shared C_ZERO constant for an undefined variable --
; a silent trap.  Creating on first mention matches the
; original's VARPTR, which also goes through PTRGET.
;
; The result rides UFLOAT (unsigned): every variable-space
; address is below ram_size ($28000), far under 2^24, so the
; FP result is always exact.
;---------------------------------------------------------------------
FE_VPTR BSR     CHRGET          ; step past the VARPTR token
        BSR     CHKOPN          ; '(' -- leaves D0/A6 on the name
        MOVEQ   #1,D5           ; create the variable if missing
        BSR     PTRGET          ; VARPNT -> the value field
        BSR     CHKCLS          ; ')'
        MOVE.L  VARPNT(A5),D0
        BRA     UFLOAT          ; FAC := the address; RTS via it

;---------------------------------------------------------------------
; PUSHH / POPH -- PUSH / POP (R2.6 batch 3, Hu-BASIC inflow;
; tokens $DA / $DB).  Semantics ruling (Kyo, 2026-11-28): a
; pure stack.  PUSH expr[,expr...] evaluates each expression
; left to right and pushes its value, tagged with its type
; (entry tag: 0 = FP, 1 = INT).  POP var[,var...] pops into
; variables left to right, so the last value pushed is the
; first one popped (PUSH A,B / POP A,B swaps A and B; a
; save/restore writes POP B,A).  Batch 3 was numeric and %
; only; R2.6a item 3 (2026-12-01) adds strings.
;
; The stack is a fixed block at the top of string
; space, above the FRETOP ceiling (see the data block
; at the end of this part): 96 entries of 8 bytes
; (PSPSTK; R2.12: each entry is a slot image -- FP image
; with type 0 at +7, INT int32 at +0 with type 1, string
; image with type $FF), the pointer in PSPPNT.  Overflow is
; ?OM ERROR; POP on an empty stack is ?FC ERROR.  PSPPNT is
; reset by CLEARC only (44-core-a3 / 44-core-a3-v), so the
; stack dies at RUN / CLEAR / NEW but survives READY: it is
; data like the variables, not control state, and direct-
; mode PUSH / POP on separate lines works.  (Batch 3 as
; shipped also reset it at READY; corrected 2026-11-29
; after the hardware smoke showed POP ?FC on the next line.)
;
; String entries (type $FF) hold the length word at +4/+5
; and a pointer at +0 -- not to the source string, whose
; data GC can
; move, but to a COPY of its bytes in a private pool
; (PSPOOL, 1024 bytes, bump pointer PSPBUMP, also reset by
; CLEARC).  PUSH copies the bytes in; POP materialises a
; fresh string from them (STRINI + MOVSTR + PUTNEW, then
; PUTSTR into the target).  The pool is a stack too: pops
; are strictly LIFO, so a popped string entry's bytes are
; always the pool top and PSPBUMP rewinds over them.  Pool
; exhaustion is ?OM ERROR, like stack exhaustion.  A type
; mismatch between entry and POP target is ?TM ERROR, in
; both directions.
;
; POP loads the popped value into FAC only AFTER PTRGET has
; the target (PTRGET's subscript evaluation would clobber
; FAC -- the same reason LETCORE evaluates its RHS after
; PTRGET), then stores through LETCORE's own tail
; (ST_SLOT for an FP target, STO_INT32 for a % target),
; so every LET conversion applies unchanged.  An entry holds
; only one form, which is exactly the R2.10 value model: an
; INT entry pops as a lazy INT (VALTYP 1) and ST_SLOT
; stores it as an INT slot (R2.11).
; The FP form's sign rides the image's +6 byte (R2.12 slot
; image; the pre-R2.12 entry carried FACSIGN at +6 beside a
; packed field for the same reason, R2.6a fixup 2026-12-03).
; The extension byte is dropped at PUSH, as it always was:
; POP's store rounds, exactly as LET from an unrounded FAC.
;---------------------------------------------------------------------
PUSHH   BSR     FRMEVL          ; value -> FAC
        MOVEA.L PSPPNT,A0       ; entry room is checked once,
        CMPA.L  #PSPSTK+768,A0  ; for numbers and strings alike
        BCC     OMERR           ; stack full: ?OM ERROR
        TST.B   VALTYP(A5)
        BMI.S     PUSH_STR        ; a string value (R2.6a item 3)
        BSR     FAC2I           ; R2.10: derive FACINT if code 2
        BEQ.S     PUSH_F        ; (a stale tag pushes as FP)
        MOVE.L  FACINT(A5),(A0)     ; INT: int32 at +0, type 1
        CLR.L   4(A0)
        MOVE.B  #1,7(A0)
        BRA.S     PUSH_D
PUSH_F  MOVE.L  FAC(A5),(A0)        ; FP: the FAC image verbatim,
        MOVE.L  FAC+4(A5),4(A0)     ; extension byte dropped and
        CLR.B   5(A0)           ; type 0 (the slot form)
        CLR.B   7(A0)
PUSH_D  ADDA.L  #8,A0
        MOVE.L  A0,PSPPNT
        BSR     CHRGOT          ; ',' -> another expression
        CMPI.B  #$2C,D0
        BNE.S     PUSH_R          ; terminator: EXEC takes it
        BSR     CHRGET          ; consume ',' and prime the next
        BRA     PUSHH
PUSH_R  RTS

PUSH_STR                        ; the value's FAC image (entry
                                ; room was checked in PUSHH; pool
                                ; room is checked before any copy,
                                ; so a failed PUSH changes nothing)
        MOVEQ   #0,D2
        MOVE.W  FAC+4(A5),D2    ; length word (FAC image)
        ROR.W   #8,D2
        MOVEA.L PSPBUMP,A2      ; pool write position
        MOVE.L  A2,D0
        ADD.L   D2,D0
        CMP.L   #PSPOOL+1024,D0
        BHI     OMERR           ; pool full: ?OM ERROR
        MOVEA.L FAC(A5),A1          ; source data (FAC image)
        MOVE.L  A2,D3           ; the entry's data pointer
        MOVE.W  D2,D0           ; copy the bytes in (the pool is
        BEQ.S     PS_WR           ; outside string space, so GC
PS_CPL  MOVE.B  (A1)+,(A2)+     ; can never move them)
        SUBQ.W  #1,D0
        BNE     PS_CPL
PS_WR   MOVE.L  A2,PSPBUMP
        MOVE.L  D3,(A0)         ; pool data pointer at +0
        MOVE.W  D2,D0           ; length word at +4/+5, pad 0,
        ROR.W   #8,D0           ; type $FF (the slot image)
        MOVE.W  D0,4(A0)
        MOVE.W  #$00FF,6(A0)
        MOVEA.L FACDSC(A5),A0       ; release the value's temp slot,
        BSR     FRETMP          ; if it was one (a variable's own
                                ; descriptor is left alone)
        MOVEA.L PSPPNT,A0
        BRA     PUSH_D

POPH    MOVEA.L PSPPNT,A0       ; empty check, at the head of
        CMPA.L  #PSPSTK,A0      ; every iteration
        BEQ     FCERR           ; nothing to pop: ?FC ERROR
        MOVEQ   #1,D5           ; create the variable if needed
        BSR     PTRGET          ; target -> VARPNT, VALTYP:INTFLG
        MOVE.L  VARPNT(A5),FORPNT(A5)
        MOVE.W  VALTYP(A5),D7       ; the target's type word
        MOVEA.L PSPPNT,A0       ; peek at the top entry (PSPPNT
        SUBA.L  #8,A0           ; moves only once the pop is
        CMPI.B  #$FF,7(A0)          ; known to succeed)
        BEQ.S     POP_STR         ; a string entry (type $FF)
        TST.W   D7
        BMI     TMERR           ; numeric entry, string target
        MOVE.L  A0,PSPPNT       ; (PTRGET is done: FAC is ours)
        MOVE.B  7(A0),VALTYP(A5)    ; the popped value's type code
        TST.B   VALTYP(A5)          ; (slot type 0 = FP, 1 = lazy INT)
        BNE.S     POP_I
        BSR     LD_SLOT         ; FP: the slot image into FAC
                                ; (VALTYP := 0, FACOV = 0; the
                                ; sign rides +6, see PUSHH)
        BRA.S     POP_S
POP_I   MOVE.L  (A0),D0         ; INT: restore FACINT (at +0)
        MOVE.L  D0,FACINT(A5)
POP_S   TST.B   D7
        BMI.S     POP_INT         ; % target (LETCORE's LET_INT)
POP_STF MOVEA.L FORPNT(A5),A0   ; FP target: ST_SLOT stores the
                                ; value (INT stays INT, R2.11)
        BSR     ST_SLOT         ; FP target (LETCORE's tail)
        BRA.S     POP_N
POP_INT BSR     STO_INT32       ; % target (FORPNT, as LETCORE)
POP_N   BSR     CHRGOT          ; ',' -> another variable
        CMPI.B  #$2C,D0
        BNE.S     POP_R           ; terminator: EXEC takes it
        BSR     CHRGET          ; prime the next name
        BRA     POPH
POP_R   RTS

POP_STR TST.W   D7
        BPL     TMERR           ; string entry, numeric target
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; length word
        ROR.W   #8,D0
        BSR     STRINI          ; a fresh block staged in DSCBUF
        MOVEA.L PSPPNT,A0       ; re-find the entry (STRINI and
        SUBA.L  #8,A0           ; a GC inside it clobber A0; the
                                ; pool bytes cannot move)
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word for MOVSTR
        ROR.W   #8,D2
        MOVEA.L (A0),A0         ; source: the pool bytes
        MOVEA.L DSCBUF(A5),A1       ; destination: the fresh block
        BSR     MOVSTR          ; copy (FRESPC advances, as in CAT)
        BSR     PUTNEW          ; FAC+4 := the temp descriptor
        MOVEA.L PSPPNT,A0       ; take the entry off, and rewind
        SUBA.L  #8,A0           ; the pool over its bytes (LIFO:
        MOVE.L  A0,PSPPNT       ; they were the pool top)
        MOVE.L  (A0),PSPBUMP
        BSR     PUTSTR          ; FORPNT = target: take it over
        BRA     POP_N

;---------------------------------------------------------------------
; SWAPH -- SWAP var,var (R2.6 batch 4; MS-Extended / Hu-BASIC
; form).  The two targets must have the same type (FP, % or
; string); a mismatch is ?TM ERROR.  FP/string fields are
; 8-byte slots (R2.11; %: the int32 at +0..+3), so the swap
; is a raw field exchange -- for strings that
; exchanges the descriptors and copies no data, exactly the
; original's semantics.  Array elements work (PTRGET
; resolves them, as for POP).
;---------------------------------------------------------------------
SWAPH   MOVEQ   #1,D5           ; create the variable if needed
        BSR     PTRGET          ; first target -> VARPNT
        MOVE.L  VARPNT(A5),FORPNT(A5)   ; park it (LETCORE's scratch)
        MOVE.W  VALTYP(A5),-(SP)    ; its type word
        MOVE.B  #$2C,D0         ; ','
        BSR     SYNCHR
        MOVEQ   #1,D5
        BSR     PTRGET          ; second target -> VARPNT
        MOVE.W  VALTYP(A5),D7
        MOVE.W  (SP)+,D0
        EOR.W   D0,D7           ; any type difference?
        ANDI.W  #$8080,D7       ; (VALTYP sign, INTFLG sign)
        BNE     TMERR           ; mismatched types: ?TM ERROR
        MOVEA.L FORPNT(A5),A0
        MOVEA.L VARPNT(A5),A1
        MOVE.L  (A0),D0         ; exchange the fields: 8-byte
        MOVE.L  (A1),(A0)       ; slots (FP/string, R2.11), or
        MOVE.L  D0,(A1)         ; just the int32 for % targets
        TST.B   INTFLG(A5)      ; (a % array element is 4 bytes;
        BMI.S     SW_R          ; a % scalar's type byte is 1
        MOVE.L  4(A0),D0        ; on both sides already)
        MOVE.L  4(A1),4(A0)
        MOVE.L  D0,4(A1)
SW_R    RTS

;---------------------------------------------------------------------
; LBLH -- a label definition, executed (R2.6 batch 4): the
; marker is a no-op.  Skip the name and let EXEC continue at
; the ':' or the line end.  Entered primed on the name's
; first character (FT_PRIME); exits with A6/D0 on the
; terminator, like every other statement.
;---------------------------------------------------------------------
LBLH    BSR   CRNALN
        BNE.S   LBLH_R            ; not a name char: done
        BSR   CHRGET
        BRA   LBLH
LBLH_R  RTS

; The PUSH/POP stack block.  PSPPNT's initial value is the
; empty stack; CLEARC restores it (and PSPBUMP) on every
; run/clear.
;
; R2.6a item 3 (Kyo's ruling, 2026-12-02): the two big
; blocks no longer live in the image -- which the rvm
; target needs, sitting 114 bytes under the $7000
; kernel-home ceiling before this batch.  PSPSTK and
; PSPOOL are fixed addresses in the top 1792 bytes of
; string space ($3F100-$3F7FF), a slice the allocator
; is barred from by the FRETOP ceiling (STRTOPV =
; MEMSIZ - PSPRESV, enforced in GARBAG, CLEARC and the
; boot init): strings descend from the ceiling and can
; never reach the store, the landing zone's tenants
; (ASM.BAS, the loader, user binaries) grow up from
; $30000 toward it and stop tens of KB short, and the
; CPU stack keeps its own ground above MEMSIZ.  (Two
; placements were tried and measured first: the very
; top of RAM is the CPU stack's descent path, and any
; slice below MEMSIZ without the ceiling is simply
; string space the allocator will legitimately fill.)
; MEMSIZ and the banner are unchanged; FRE(0) reads
; 1792 less, the honest price of interpreter-owned
; memory.  The reserve is 1792 and not more because
; BCOMP, the heaviest string consumer in the gate
; set, peaks within ~2.6 KB of the old ceiling on
; its tightest test: the pool is 1024 bytes so the
; compiler keeps ~0.8 KB of slack there.  The blocks' contents are never initialised:
; the pointers gate every access, an entry is only
; ever read after PUSH wrote it, and CLEARC resets
; both pointers.  (As DS reserves they were filled
; with $FF in the image, which made an unwritten entry
; visibly poisoned; that was a debugging nicety, not
; a correctness need.)
        EVEN
PSPPNT  DC.L    PSPSTK
PSPBUMP DC.L    PSPOOL
; (PSPSTK/PSPOOL: see 10-config-* -- r28-64k Step 1 moved
; the absolute EQU values there; PSPPNT/PSPBUMP above and
; the CLEARC resets still reference the symbols.)
; (No PSPEND EQU: an EQU over a DS-defined label mis-evaluates
; in asm68k-py's fixpoint -- it produced $55F0 for PSPSTK+768
; when PSPSTK is $4DC8.  The limit is written inline at the
; one use site, where pass 2 sees the final label value.)
