;---------------------------------------------------------------------
; CHR$ -- the original's CHRSTR: convert the argument to a byte
; (CONINT: 0..255, else ?IQ ERROR) and build a one-character
; string in string space (GETSPA, so a shortage runs GC first).
; The descriptor is staged in DSCBUF and pushed onto the temp
; descriptor stack by PUTNEW, as for a string literal (FE_STR);
; its address is left in FAC+4 with VALTYP set.
;---------------------------------------------------------------------
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
FE_CHR  BSR     CHRGET          ; step past the CHR$ token
        BSR     CHKOPN
        BSR     FRMEVL          ; argument -> FAC
        BSR     CHKCLS
        BSR     CHKNUM          ; ?TM ERROR on a string argument
        BSR     GETBYTE         ; D2.B = the byte
        MOVE.W  D2,-(SP)        ; GETSPA (and a GC inside it) may
        MOVEQ   #1,D0           ; clobber D2: park the character
        BSR     GETSPA          ; FRESPC = the byte's address
        MOVE.W  (SP)+,D2
        MOVEA.L FRESPC(A5),A0
        MOVE.B  D2,(A0)         ; the character itself
        MOVE.B  #1,DSCBUF+4(A5)     ; descriptor: length 1 (word:
        CLR.B   DSCBUF+5(A5)        ; low at +4, high at +5)
        MOVE.L  FRESPC(A5),DSCBUF(A5)   ; pointer to the character
        BRA     PUTNEW          ; push it as a temp (PUTNEW sets
                                ; FAC/FACDSC/VALTYP); RTS via it
;---------------------------------------------------------------------
; String literal (the original's STRLIT/STRLT2): stage the
; descriptor in DSCBUF and push it as a temp with PUTNEW.  A
; literal in program text is shared in place; a literal whose
; data sits below TXTTAB lives in the input buffer (a direct
; statement) and would be overwritten by the next line read, so
; it is copied into string space first -- the original tests the
; literal's page against the input buffer's for the same reason.
;---------------------------------------------------------------------
FE_STR  MOVE.L  A6,D0
        ADDQ.L  #1,D0           ; body starts after the quote
        MOVEA.L D0,A1
FE_SS   MOVE.B  (A1),D1
        BEQ   FE_SD
        CMPI.B  #$22,D1
        BEQ   FE_SD
        ADDQ.L  #1,A1
        BRA   FE_SS
FE_SD   MOVE.L  A1,D1
        SUB.L   D0,D1           ; length (a byte, as in the original)
        MOVE.L  D0,STRNG1(A5)       ; park the literal's start NOW: the
                                ; CHRGET below rewrites D0 (an early
                                ; M5a bug had the copy read from the
                                ; clobbered value -- the ZP base --
                                ; and faithfully copy its zeros)
        MOVE.B  D1,DSCBUF+4(A5)     ; staged descriptor: length (a
        CLR.B   DSCBUF+5(A5)        ; line literal fits a byte:
                                ; the 255-character line spec),
                                ; pointer
        MOVE.L  D0,DSCBUF(A5)
        MOVEA.L A1,A6           ; at the closing quote or NUL
        TST.B   (A6)
        BEQ   FE_NQ
        BSR     CHRGET          ; step past the closing quote
FE_NQ   MOVE.L  STRNG1(A5),D0       ; literal below the program area?
        CMP.L   TXTTAB(A5),D0
        BCC   FE_PN             ; no: program text, share it
        MOVEQ   #0,D2           ; yes: copy it into string space
        MOVE.B  D1,D2           ; (STRINI and a GC inside it keep
        MOVE.W  D2,D0           ; A6 and STRNG1, but not D2)
        MOVE.W  D2,-(SP)
        BSR     STRINI          ; DSCBUF := {length, string space}
        MOVE.W  (SP)+,D2
        MOVEA.L STRNG1(A5),A0       ; copy the literal's bytes up
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR
FE_PN   BRA     PUTNEW          ; push the descriptor as a temp

;---------------------------------------------------------------------
; The remaining performers.  TAND/ORPERF: integer AND/OR via
; AYINT on both sides (TAND/OR).  EQUOP: NOT (EQUL's performer).
; RELOPS: relational comparison (RELOPS/NUMCMP); string
; comparison is M4.  FPWRT (^) arrived in M5d (see FPWR below).
;---------------------------------------------------------------------
; R2-M2 wrappers (D2): MATPERF's AND/OR/NOT/unary-minus entries
; point here.  With both operands INT, AND/OR run as int32
; bitwise ops and NOT as the int32 complement, returning INT
; through SFLOAT32.  Otherwise control falls into the original
; performers below, whose AYINT 16-bit path and GIVAYF result
; keep the pre-R2 behaviour byte-exact (VALTYP ends 0 via
; GIVAYF).  INEGOP is a wrapper, not a change to NEGOP itself:
; NEGOP stays a pure FP sign flip for its direct internal
; callers.  -(-2147483648) overflows int32 and promotes to FP
; (D3): materialise the exact shadow, flip its sign, and the
; result is exactly +2147483648 as FP.  R2.10: code-2
; operands derive FACINT first; a stale tag drops to FP and
; the original AYINT path rules, as fetch-time validation
; did before.
;---------------------------------------------------------------------
IAND    TST.B   ARGTYP(A5)      ; stacked INT: ARGINT valid
        BEQ     TAND
        TST.B   VALTYP(A5)
        BEQ     TAND
        BSR     FAC2I
        BEQ     TAND
        MOVE.L  ARGINT(A5),D0
        AND.L   FACINT(A5),D0
        BRA     SFLOAT32
IOR     TST.B   ARGTYP(A5)      ; stacked INT: ARGINT valid
        BEQ     ORPERF
        TST.B   VALTYP(A5)
        BEQ     ORPERF
        BSR     FAC2I
        BEQ     ORPERF
        MOVE.L  ARGINT(A5),D0
        OR.L    FACINT(A5),D0
        BRA     SFLOAT32
INOT    BSR     FAC2I
        BEQ     EQUOP
        MOVE.L  FACINT(A5),D0
        NOT.L   D0
        BRA     SFLOAT32
INEGOP  BSR     FAC2I
        BEQ     NEGOP           ; FP operand: the plain sign flip
        MOVE.L  FACINT(A5),D0
        CMPI.L  #$80000000,D0
        BEQ     INEG_P          ; -(-2^31) overflows: promote (D3)
        NEG.L   D0
        BRA     SFLOAT32
INEG_P  BSR     FAC2FP          ; exact shadow, then flip it
        CLR.B   VALTYP(A5)
        BRA     NEGOP
TAND    MOVEQ   #0,D5           ; shared 16-bit path (D5: 0 AND,
        BRA     TP_GO           ; 1 OR; AYINT/CP_A2F keep D5)
ORPERF  MOVEQ   #1,D5
TP_GO   BSR     AYINT
        MOVE.B  FAC+2(A5),D6
        MOVE.B  FAC+3(A5),D7
        BSR     CP_A2F
        BSR     AYINT
        TST.B   D5
        BNE     TP_OR
        AND.B   FAC+2(A5),D6
        AND.B   FAC+3(A5),D7
        BRA     TP_ST
TP_OR   OR.B    FAC+2(A5),D6
        OR.B    FAC+3(A5),D7
TP_ST   MOVE.B  D6,D0
        LSL.W   #8,D0
        MOVE.B  D7,D0
        BRA     GIVAYF
EQUOP   BSR     AYINT
        MOVE.B  FAC+2(A5),D0
        EORI.B  #$FF,D0
        LSL.W   #8,D0
        MOVE.B  FAC+3(A5),D0
        EORI.B  #$FF,D0
        BRA     GIVAYF
RELOPS  MOVE.B  CPRSTR(A5),D0
        BSR     CHKVAL
        TST.B   CPRSTR(A5)
        BNE     STRCMP          ; M5a: string comparison (STRCMP
                                ; frees both operand temps, compares
                                ; lexicographically, and finishes
                                ; through the same mask mapping as
                                ; the numeric path's REL_T)
        TST.B   ARGTYP(A5)      ; R2.10: a stacked INT (code 1,
        BEQ     REL_FP          ; FACINT valid) against an INT
        BSR     FAC2I           ; FAC (deriving first) compares
        BEQ     REL_FP          ; in int32 directly; an FP or
                                ; stale-tag side takes the
                                ; shadow path below
        MOVE.L  ARGINT(A5),D0
        CMP.L   FACINT(A5),D0   ; ARG - FAC, signed
        BGT     REL_IL          ; ARG > FAC: FAC < ARG, bit 1
        BEQ     REL_IE          ; equal, bit 2
        MOVEQ   #4,D1           ; FAC > ARG, bit 4
        BRA     REL_T
REL_IL  MOVEQ   #1,D1
        BRA     REL_T
REL_IE  MOVEQ   #2,D1
        BRA     REL_T
REL_FP  CMPI.B  #1,ARGTYP(A5)   ; stage a valid ARG shadow
        BNE     REL_FG
        BSR     ARG2FP
REL_FG
        MOVE.B  ARISGN(A5),D0       ; R3: ARG is register-form now,
        ORI.B   #$7F,D0         ; so stage its packed form in
        AND.B   D0,ARG(A5)      ; RESULT for FCOMP (sign packed
        MOVE.B  ARG+4(A5),RESULT(A5)    ; into m1, as before)
        MOVE.B  ARG(A5),RESULT+1(A5)
        MOVE.B  ARG+1(A5),RESULT+2(A5)
        MOVE.B  ARG+2(A5),RESULT+3(A5)
        MOVE.B  ARG+3(A5),RESULT+4(A5)
        LEA     RESULT(A5),A0
        BSR     FCOMP           ; D0: 1 / 0 / $FF (packed vs FAC)
        MOVEQ   #4,D1           ; map to the mask bit: FAC>ARG: 4,
        CMPI.B  #1,D0           ; equal: 2, FAC<ARG: 1
        BEQ   REL_T
        MOVEQ   #2,D1
        TST.B   D0
        BEQ   REL_T
        MOVEQ   #1,D1
REL_T   AND.B   CPRMASK(A5),D1
        BNE   REL_TRUE
        MOVEQ   #0,D0
        BRA   REL_F
REL_TRUE MOVEQ  #-1,D0
REL_F   BRA     FLOAT_BYTE      ; (FLOAT_BYTE sets VALTYP := 0)      ; FAC := -1 (true) or 0 (false)
; (The ^ performer FPWR itself lives in the M5d section below.)

;---------------------------------------------------------------------
; LETCORE -- variable = expression.  (LET.)  LETH is the
; statement entry.  The target's VALTYP/INTFLG are saved across
; the evaluation (FRMEVL's PTRGET overwrites them), then the
; original's type checks apply.  String assignment is PUTSTR
; (M5a; FORPNT still holds the target's value address).
;---------------------------------------------------------------------
LETCORE MOVEQ   #1,D5           ; create the variable if needed
        BSR     PTRGET
        MOVE.L  VARPNT(A5),FORPNT(A5)
        MOVE.B  #$B2,D0         ; '=' token
        BSR     SYNCHR
        MOVE.W  VALTYP(A5),-(SP)    ; target VALTYP:INTFLG
        BSR     FRMEVL
        MOVE.W  (SP)+,D7
        TST.B   VALTYP(A5)
        BMI   LET_RS          ; result is a string
        TST.W   D7
        BMI     TMERR           ; target string, result numeric
        TST.B   D7
        BMI     STO_INT32       ; integer target
        MOVEA.L FORPNT(A5),A0
        BSR     ST_SLOT         ; FP target: 8-byte slot store
        RTS                     ; (INT stays INT, R2.11)
LET_RS  TST.W   D7
        BPL     TMERR           ; target numeric, result string
        BRA     PUTSTR          ; M5a: the original's PUTSTR rules
                                ; (copy a variable-owned string-space
                                ; string first, take over a temp,
                                ; share anything else); RTS via it
LETH    BRA     LETCORE         ; FETCH already primed the first
                                ; letter (A6/D0), as for implicit LET

;---------------------------------------------------------------------
; STO_INT32 -- store the FAC number into the % variable (or %
; array element) at FORPNT, as an int32 (R2-M1, D5/D7: Kyo
; approved widening % from int16 to int32).  An INT result
; stores FACINT directly.  An FP result keeps the original LET
; chain's shape -- ROUND_FAC first, then a floor conversion --
; with AYINT's 16-bit gate replaced by an int32 range check:
; after rounding, a value outside signed int32 is ?IQ ERROR
; (the same error AYINT raised).  The floor semantics are the
; inherited ones, verified against the pre-R2 build: 2.5 -> 2,
; 3.5 -> 3, -2.5 -> -3 (QINT's arithmetic shift floors).
; Exponent 160 is the [2^31, 2^32) band: positive is always
; out of range; negative fits only as exactly -2147483648.
;---------------------------------------------------------------------
STO_INT32 BSR   FAC2INT         ; convert FAC to an int32 in
                                ; FACINT (the chain below)
SI_STORE MOVEA.L FORPNT(A5),A0
        MOVE.L  FACINT(A5),(A0)     ; the 4-byte store (big-endian
        MOVE.L  FORPNT(A5),D0       ; long at an even address).
        CMP.L   VARTAB(A5),D0       ; R2.11: a % SCALAR slot also
        BCS     SI_R                ; gets its type byte (array
        CMP.L   ARYTAB(A5),D0       ; elements are 4-byte fields;
        BCC     SI_R                ; RVM targets fall outside the
        CLR.L   4(A0)               ; scalar area and skip this)
        MOVE.B  #1,7(A0)
SI_R    RTS

;---------------------------------------------------------------------
; FAC2INT -- convert FAC to an int32, left in FACINT with
; VALTYP := 1 (R2-M3: factored out of STO_INT32 so the \ and
; MOD performers convert their operands with the very same
; chain the FP->% assignment uses, D2).  An INT FAC passes
; through unchanged.  An FP FAC keeps the assignment chain:
; ROUND_FAC (mantissa rounding), the int32 range check (out of
; range is ?IQ, the error AYINT raised), then QINT's floor --
; the measured semantics are a floor: 2.5 -> 2, -2.5 -> -3,
; 5.5 -> 5, -5.5 -> -6.  FAC itself is destroyed (rounded and
; converted in place by QINT).  Exponent 160 is the [2^31, 2^32)
; band: positive is always out of range; negative fits only as
; exactly -2147483648.
;---------------------------------------------------------------------
FAC2INT BSR     FAC2I           ; derive FACINT if code 2
        BNE   FC2_R             ; INT result: FACINT is the value
        BSR     ROUND_FAC       ; FP result: round, range-check,
        TST.B   FAC+4(A5)             ; then floor via QINT (the chain)
        BEQ   FC2_Q             ; zero: QINT clears the field
        CMPI.B  #$A0,FAC+4(A5)
        BHI   IQERR             ; exponent > 160: |value| >= 2^32
        BEQ   FC2_E160
        BRA   FC2_Q
FC2_E160 TST.B  FACSIGN(A5)
        BPL   IQERR             ; positive >= 2^31: out of range
        CMPI.B  #$80,FAC(A5)      ; negative: exactly -2^31 only --
        BNE   IQERR             ; mantissa $80000000, extension 0
        TST.B   FAC+1(A5)
        BNE   IQERR
        TST.B   FAC+2(A5)
        BNE   IQERR
        TST.B   FAC+3(A5)
        BNE   IQERR
        TST.B   FACOV(A5)
        BNE   IQERR
FC2_Q   BSR     QINT            ; integer part -> mantissa long
        MOVE.L  FAC(A5),FACINT(A5)  ; R3: keep FACINT current
        MOVE.B  #1,VALTYP(A5)       ; FAC now holds a lazy INT
                                ; (QINT destroyed the shadow form)
FC2_R   RTS

;---------------------------------------------------------------------
; FOR frames.  The original keeps FOR frames on the CPU stack;
; this port does the same, but links them with a FORSP pointer
; (the original's raw stack scan does not translate to a stack
; that also holds 4-byte return addresses).  A frame is 40 bytes
; (R2.12: step/limit are 8-byte FAC images, the packed 5-byte
; stride-2 fields and the INT double-holding at +44/+48 are
; gone; was 52 bytes):
;   +0  marker byte (below)    +1  step signum (0/1/$FF, the
;                                  NEXT exit test's sign byte)
;   +2  FORPNT (long)          +6  pad word
;   +8  step FAC image (8)     +16 limit FAC image (8)
;   +24 CURLIN (long)          +28 CURLINP (long)
;   +32 resume TXTPTR (long)   +36 previous FORSP (long)
; An image is the R2.11 slot form: +0 mantissa long (or int32),
; +4 exponent, +5 extension 0, +6 sign, +7 type (0 FP / 1 INT).
; FORSP = STACKTOP means "no frames".  The NEXT exit test is
; the original's (FOR/NEXT in flow1.s/eval.s).
; R2-M3 (D4): the marker byte at +0 selects the NEXT path --
; $81 = the original FP frame (FP variable), $82 = an INT frame
; (% variable, INT limit and step: the images carry type 1
; with the int32 at +0 and NEXT adds/compares in int32),
; $83 = an FP frame over a % variable (% variable but FP limit
; or step: NEXT runs the FP add and stores through STO_INT32).
; $81/$83 images are always FP form (an INT limit/step is
; materialised to its exact shadow at FOR time, as the packed
; form held it before); only $82 carries type-1 images.
; Nothing else reads the marker: GTFORPNT matches on FORPNT
; alone and RETURN restores FORSP wholesale from the GOSUB
; frame.
; R2.7: WHILE frames share this list and layout with marker
; $84 (FORPNT field 0, only +24/+28/+32/+36 live), so the
; NX_EXIT pop, the FORSP walk and RETURN's wholesale restore
; all treat them uniformly; GTFORPNT skips them (a named NEXT
; by the +2 mismatch, a bare NEXT explicitly).
;---------------------------------------------------------------------
GTFORPNT MOVEA.L FORSP(A5),A2       ; find the frame for FORPNT
        SUBA.L  A3,A3           ; A3 := predecessor (0 = topmost)
GT_L    CMPA.L  #STACKTOP,A2
        BEQ   GT_NF
        TST.L   FORPNT(A5)
        BNE   GT_CMP
        CMPI.B  #$84,(A2)       ; R2.7: a bare NEXT skips WHILE
        BEQ   GT_WSK            ; frames (they have no variable
                                ; to adopt; a named NEXT walks
                                ; past them by the +2 mismatch)
        MOVE.L  2(A2),FORPNT(A5)    ; bare NEXT: adopt the top frame
GT_CMP  MOVE.L  2(A2),D0
        CMP.L   FORPNT(A5),D0
        BEQ   GT_FD
        MOVEA.L A2,A3
        MOVEA.L 36(A2),A2
        BRA   GT_L
GT_WSK  MOVEA.L A2,A3
        MOVEA.L 36(A2),A2
        BRA   GT_L
GT_FD   MOVEQ   #1,D0
        RTS
GT_NF   MOVEQ   #0,D0
        RTS
; FOR_TYP -- (A0) := 1 if FAC is INT (deriving FACINT from a
; code-2 shadow first; a stale tag rules FP), else 0.
FOR_TYP BSR     FAC2I
        BEQ     FT_FP
        MOVE.B  #1,(A0)
        RTS
FT_FP   CLR.B   (A0)
        RTS
PSH_FACIMG MOVEA.L (SP)+,A0    ; park the return address: the
        BSR     FAC2FP          ; R2.12: push FAC as an 8-byte
        BSR     ROUND_FAC       ; FAC image (rounded, the old
        MOVE.L  FAC+4(A5),D0    ; packed boundary) UNDER it --
        ANDI.L  #$FF00FF00,D0   ; control long with extension and
        MOVE.L  D0,-(SP)        ; type bytes zeroed (FP form),
        MOVE.L  FAC(A5),-(SP)   ; then the mantissa long, so the
        MOVE.L  A0,-(SP)        ; image reads +0 mantissa, +4 exp
        RTS
FORH    MOVE.L  (SP)+,FORRET(A5)    ; park the dispatch return address:
        MOVE.B  #$80,SUBFLG(A5)     ; the frame pushed below would bury
        BSR     LETCORE         ; it (FETCH already primed the first
                                ; letter: A6/D0 as PTRGET wants)
        CLR.B   SUBFLG(A5)
        CLR.B   FORVINT(A5)         ; R2-M3 (D4): remember whether the
        MOVEA.L FORPNT(A5),A0       ; loop variable is a % variable --
        TST.B   -8(A0)          ; its name's first byte (at
        BPL     FOR_VN          ; FORPNT-8 since item 5 widened
                                ; the name field; was -2) carries
                                ; the $80 mark
        MOVE.B  #1,FORVINT(A5)      ; PTRGET put there for '%'
FOR_VN  BSR     GTFORPNT        ; re-entering FOR for the same
        TST.B   D0              ; variable discards the old frame
        BEQ   FOR_NF
        MOVE.L  36(A2),D0       ; (unlink it from the FORSP list;
        MOVE.L  A3,D1           ; the bytes stay as inert stack
        BNE   FOR_UL          ; garbage, as in the original the
        MOVE.L  D0,FORSP(A5)        ; discarded frame is not reused)
        BRA   FOR_NF
FOR_UL  MOVE.L  D0,36(A3)
FOR_NF  MOVE.L  A6,-(SP)        ; find the statement terminator
        BSR     DATAN           ; (the loop's resume point)
        MOVE.L  A6,D3
        MOVE.L  (SP)+,A6
        MOVE.L  FORSP(A5),-(SP)     ; frame +36: previous FORSP
        MOVE.L  D3,-(SP)        ; resume TXTPTR
        MOVE.L  CURLINP(A5),-(SP)
        MOVE.L  CURLIN(A5),-(SP)
        MOVE.B  #$A4,D0         ; TO token
        BSR     SYNCHR
        BSR     CHKNUM
        BSR     FRMNUM          ; limit -> FAC
        LEA     FORLINT(A5),A0  ; R2-M3: park the limit's type
        BSR     FOR_TYP         ; (R2.10: derive FACINT if code 2)
        MOVE.L  FACINT(A5),FORILIM(A5)  ; int32 value (the step's FRMNUM
                                ; below overwrites FACINT; an $82
                                ; frame's limit image is rewritten
                                ; to INT form from this at classify)
        BSR     PSH_FACIMG      ; push the limit image (+16)
        BSR     CHRGOT          ; STEP ?
        CMPI.B  #$A9,D0
        BNE   FOR_DS
        BSR     CHRGET
        BSR     FRMNUM          ; step -> FAC
        LEA     FORSINT(A5),A0  ; R2-M3: the step's type
        BSR     FOR_TYP
        BRA   FOR_ST
FOR_DS  LEA     CON_ONE(PC),A0  ; default step 1
        BSR     LD_FAC
        MOVE.B  FORLINT(A5),FORSINT(A5) ; R2-M3: a default step is INT 1
        MOVE.L  #1,FACINT(A5)       ; exactly when the limit is INT
FOR_ST  BSR     SIGN_FAC        ; park the step signum for the
        MOVE.B  D0,FORSGN(A5)   ; frame's +1 byte, then push the
        BSR     PSH_FACIMG      ; step image (+8)
        CLR.W   -(SP)           ; frame +6 pad word
        MOVE.L  FORPNT(A5),-(SP)    ; frame +2
        MOVE.B  #$81,-(SP)      ; the FOR token marker (provisional:
                                ; R2-M3 rewrites it for % variables;
                                ; the byte push takes a word slot)
        MOVE.L  SP,FORSP(A5)
        MOVEA.L SP,A2
        MOVE.B  FORSGN(A5),1(A2)    ; step signum (exit test)
        TST.B   FORVINT(A5)         ; R2-M3 (D4): classify the frame
        BEQ   FOR_DONE          ; FP variable: the $81 FP frame
        MOVE.B  #$83,(A2)       ; % variable, FP frame (unless all
        TST.B   FORLINT(A5)         ; of limit/step are INT:)
        BEQ   FOR_DONE
        TST.B   FORSINT(A5)
        BEQ   FOR_DONE
        MOVE.B  #$82,(A2)       ; INT frame: rewrite both images
        MOVE.L  FORILIM(A5),16(A2)  ; to INT form (FACINT still holds
        CLR.L   20(A2)          ; the step's int32 -- PSH_FACIMG/
        MOVE.B  #1,23(A2)       ; SIGN_FAC preserve it)
        MOVE.L  FACINT(A5),8(A2)
        CLR.L   12(A2)
        MOVE.B  #1,15(A2)
FOR_DONE MOVEA.L FORSP(A5),A2       ; FOR entry check (2026-12-04 batch;
        BSR     FOR_TEST        ; an MS-line exception to the original's
        BEQ     FOR_SKIP        ; check-at-NEXT, Kyo-approved): if the
        MOVEA.L FORRET(A5),A0       ; range is already empty, skip the body
        JMP     (A0)            ; exit by jump, not RTS: the frame
                                ; now occupies the stack top
NEXTH   MOVE.L  (SP),NEXTRET(A5)    ; park the dispatch return address:
        CLR.L   FORPNT(A5)          ; exiting pops the frame AND the
                                ; stacked return address (see NX_EXIT)
                                ; bare NEXT unless a variable named
        CMPI.B  #$41,D0         ; FETCH already primed the char
        BCS   NX_GO             ; after the NEXT token (A6/D0)
        CMPI.B  #$5A,D0
        BHI   NX_GO
        MOVEQ   #0,D5
        BSR     PTRGET
        MOVE.L  VARPNT(A5),FORPNT(A5)
NX_GO   BSR     GTFORPNT
        TST.B   D0
        BNE   NX_FD
        BRA     NFERR           ; ?NEXT WITHOUT FOR ERROR
NX_FD   MOVE.B  (A2),D0         ; R2-M3 (D4): the frame marker
        CMPI.B  #$82,D0         ; selects the NEXT path
        BEQ     NX_INT          ; $82: INT frame (int32 add/cmp)
        CMPI.B  #$83,D0
        BEQ     NX_PCT          ; $83: FP frame over a % variable
        LEA     8(A2),A0        ; $81: FAC := the step image
        BSR     LD_SLOT         ; (FP form; sign rides the image)
        MOVE.L  A2,-(SP)        ; FADD_CORE clobbers A1/A2: the
        MOVEA.L FORPNT(A5),A0       ; frame pointer rides out the
        BSR     LD_ARG_SLOT     ; add on the stack (slot may be INT)
        BSR     FADD_CORE       ; FAC := variable + step
        LEA     FAC(A5),A1     ; integral result stores as INT
        BSR     SH2INT          ; (old tagged slot fetched it
        BNE     NX_ST           ; as INT; AND/OR path parity)
        MOVE.L  D2,FACINT(A5)
        MOVE.B  #1,VALTYP(A5)
NX_ST   MOVEA.L FORPNT(A5),A0
        BSR     ST_SLOT         ; store it back
        MOVEA.L (SP)+,A2
        LEA     16(A2),A0       ; compare against the limit image
        BSR     FCOMP_IMG
        MOVE.B  1(A2),D1        ; exit iff FCOMP result - step
        SUB.B   D1,D0           ; sign byte == 0 (the original's
        BEQ   NX_EXIT         ; SEC/SBC test, verbatim)
NX_BACK MOVE.L  A2,FORSP(A5)        ; loop back: this frame is the
        MOVE.L  24(A2),CURLIN(A5)   ; top again (frames pushed after
        MOVE.L  28(A2),CURLINP(A5)  ; it are dropped from the list)
        MOVEA.L 32(A2),A6
        RTS                     ; back to EXEC at the resume point
;---------------------------------------------------------------------
; NEXTH's R2-M3 paths (D4).  NX_INT -- an INT frame: the int32
; step (image +8) is added straight to the variable's stored
; 4 bytes and the result compared against the int32 limit
; (image +16) by the step's sign -- check-at-NEXT shape.
; (The 2026-12-04 entry check mirrors this rule in FOR_TEST
; without the add; see the FOR_SKIP block below.)
; NX_PCT -- an FP frame over a % variable: the FP step/limit
; machinery of the $81 path, but the variable is loaded from
; its int32 store (through SFLOAT32 + a packed staging in
; RESULT2, so LD_ARG sees exactly what the FP path sees) and
; the sum is stored back through STO_INT32.  A fractional FP
; step therefore loses its fraction at every store -- the
; documented price of an integer variable (FOR I%=1 TO 3.5,
; step 1, still runs 1, 2, 3).
;---------------------------------------------------------------------
NX_INT  MOVEA.L FORPNT(A5),A0
        MOVE.L  (A0),D0         ; the variable's int32
        ADD.L   8(A2),D0        ; += the int32 step
        MOVE.L  D0,(A0)         ; stored back in place
        CMP.L   16(A2),D0       ; against the int32 limit
        BGT     NX_IUP          ; past it (above)
        BLT     NX_ILO          ; past it (below) or not there yet
        BRA     NX_BACK         ; exactly the limit: run again
NX_IUP  TST.L   8(A2)          ; above the limit: exit iff the
        BPL     NX_EXIT         ; step is non-negative
        BRA     NX_BACK
NX_ILO  TST.L   8(A2)          ; below the limit: exit iff the
        BMI     NX_EXIT         ; step is negative
        BRA     NX_BACK
NX_PCT  MOVEA.L FORPNT(A5),A0       ; the variable's int32 -> FAC,
        MOVE.L  (A0),D0         ; then packed into RESULT2 so
        BSR     SFLOAT32        ; LD_ARG loads it exactly as the
        LEA     RESULT2(A5),A0      ; FP path loads a packed variable
        BSR     ST_FAC
        LEA     8(A2),A0        ; FAC := the step image
        BSR     LD_SLOT
        MOVE.L  A2,-(SP)        ; FADD_CORE clobbers A1/A2: the
        LEA     RESULT2(A5),A0      ; frame pointer rides out the add
        BSR     LD_ARG          ; ARG := the variable's value
        BSR     FADD_CORE       ; FAC := variable + step
        MOVEA.L (SP)+,A2        ; (frame pointer back before
        LEA     16(A2),A0       ; STO_INT32 can clobber it)
        BSR     FCOMP_IMG       ; D0 := cmp(limit, FAC)
        MOVE.B  D0,-(SP)        ; the verdict rides out the store
        BSR     STO_INT32       ; (FORPNT still names the variable)
        MOVE.B  (SP)+,D0
        MOVE.B  1(A2),D1        ; the same exit test as the FP
        SUB.B   D1,D0           ; path: FCOMP result - step sign
        BEQ     NX_EXIT
        BRA     NX_BACK
NX_EXIT MOVE.L  36(A2),FORSP(A5)    ; pop this frame (and any above)
        LEA     40(A2),SP       ; and reclaim its stack bytes (the
        BSR     CHRGOT          ; 6502 original does this with TXS)
        CMPI.B  #$2C,D0         ; ',' -> another NEXT variable
        BNE   NX_DONE
        BSR     CHRGET
        MOVEQ   #0,D5
        BSR     PTRGET
        MOVE.L  VARPNT(A5),FORPNT(A5)
        MOVE.L  NEXTRET(A5),-(SP)  ; R2-M4 Part 0 (NEXT-fix): the LEA
                                ; above reset SP past the frame,
                                ; abandoning the dispatch return
                                ; address NX_BACK's RTS pops (it
                                ; sat just below the topmost
                                ; frame).  Re-stack the parked
                                ; copy so a comma-named loop that
                                ; CONTINUES returns correctly; if
                                ; it exits instead, its NX_EXIT
                                ; resets SP again and this copy
                                ; is abandoned like the original.
        BRA     NX_GO
NX_DONE MOVEA.L NEXTRET(A5),A0      ; exit by jump through the parked
        JMP     (A0)            ; return address (SP was reset)

;---------------------------------------------------------------------
; FOR entry check (2026-12-04 batch).  FOR_TEST applies NEXT's own
; exit rule to the freshly built frame WITHOUT the addend: INT
; frames compare in int32 (step 0 counts as non-negative, as in
; NX_INT's TST), FP frames stage the limit and run FCOMP against
; the un-stepped variable, exiting iff FCOMP result - step sign
; byte == 0 (NX_FD's test).  Returns with Z set iff the range is
; empty.  FOR_SKIP then scans the tokenised text from the FOR
; statement's terminator for the matching NEXT (depth counting;
; a NEXT's variable list counts individually; strings, REM and
; DATA are skipped so their bytes are never mistaken for tokens),
; pops the frame like NX_EXIT and lands A6 on that NEXT's
; terminator with CURLIN/CURLINP naming its line.  If no matching
; NEXT exists the scan restores the saved context and the body
; runs as before -- an implementation safety valve, NOT a spec
; guarantee (a FOR without NEXT is simply a bug; audit
; redesign-for-entrycheck-audit-2026-12-04.md).
;---------------------------------------------------------------------
FOR_TEST MOVE.B (A2),D0         ; the frame marker selects the path
        CMPI.B  #$82,D0
        BEQ   FT_INT
        CMPI.B  #$83,D0
        BEQ   FT_PCT
        MOVEA.L FORPNT(A5),A0       ; $81: FAC := the variable (slot)
        BSR     LD_SLOT
        BSR     FAC2FP          ; FCOMP reads the shadow
        BRA   FT_CMP
FT_PCT  MOVEA.L FORPNT(A5),A0       ; $83: FAC := float(the % variable)
        MOVE.L  (A0),D0
        BSR     SFLOAT32
FT_CMP  LEA     16(A2),A0       ; the limit image
        BSR     FCOMP_IMG       ; D0 := cmp(limit, FAC)
        MOVE.B  1(A2),D1        ; empty iff result - step sign == 0
        SUB.B   D1,D0
        RTS
FT_INT  MOVEA.L FORPNT(A5),A0
        MOVE.L  (A0),D0         ; the variable's int32
        CMP.L   16(A2),D0       ; against the int32 limit
        BGT     FT_IUP
        BLT     FT_ILO
        MOVEQ   #1,D0           ; exactly the limit: run (Z clear)
        RTS
FT_IUP  TST.L   8(A2)          ; above: empty iff step non-negative
        BPL     FT_EMPTY
        MOVEQ   #1,D0
        RTS
FT_ILO  TST.L   8(A2)          ; below: empty iff step negative
        BMI     FT_EMPTY
        MOVEQ   #1,D0
        RTS
FT_EMPTY MOVEQ  #0,D0           ; Z set: empty
        RTS
FOR_SKIP MOVE.L CURLINP(A5),-(SP)   ; the safety valve's saves (only the
        MOVE.L  CURLIN(A5),-(SP)    ; not-found path restores them)
        MOVE.L  A6,-(SP)        ; A6 = the FOR statement terminator
        MOVE.B  #$81,D6         ; scan FOR .. NEXT
        MOVE.B  #$82,D7
        BSR     SCANLP
        BNE     FS_NF           ; no matching NEXT: the valve
        MOVE.L  36(A2),FORSP(A5)    ; ours: pop the frame (the valve
        LEA     40(A2),SP       ; saves below it are abandoned, as
        MOVEA.L FORRET(A5),A0       ; in NX_EXIT); A6 sits on the NEXT's
        JMP     (A0)            ; terminator; EXEC continues there
FS_NF   MOVE.L  (SP)+,A6        ; no matching NEXT: restore the
        MOVE.L  (SP)+,CURLIN(A5)    ; saved context and run the body
        MOVE.L  (SP)+,CURLINP(A5)   ; as before (the safety valve)
        MOVEA.L FORRET(A5),A0
        JMP     (A0)
;---------------------------------------------------------------------
; SCANLP -- scan the tokenised text from a statement terminator
; (A6) for the close token matching one open token (R2.7: the
; FOR_SKIP scan generalised).  In: D6.B = open token (FOR $81
; or WHILE $EE), D7.B = close token (NEXT $82 or WEND $EF).
; Depth counting on the pair; strings, DATA, REM and ' tails
; are skipped raw, so token-valued bytes inside them (UTF-8
; text included) never count.  A NEXT close parses its
; variable list (a bare NEXT counts once).  Out: Z=1 found --
; A6 sits on the NEXT terminator, or just past the WEND
; token, with CURLINP/CURLIN advanced to that line; Z=0 at
; program end (context clobbered; callers that continue
; execution save it first, as FOR_SKIP does).  Clobbers
; A0, D0, D3, D4, D5; A2 is preserved.
;---------------------------------------------------------------------
SCANLP  MOVEQ   #1,D4           ; depth: our own open token
        MOVEQ   #0,D5           ; D5 != 0 while inside a string
        TST.B   (A6)            ; a statement ending its line:
        BEQ     SC_EOL          ; cross to the next line first
SC_NEXT ADDQ.L  #1,A6           ; advance, then examine (A6)
        MOVE.B  (A6),D0
        TST.B   D5
        BNE     SC_STR
        TST.B   D0
        BEQ     SC_EOL
        CMPI.B  #$22,D0         ; quote: enter a string
        BEQ     SC_QON
        CMP.B   D6,D0           ; open token: one deeper
        BEQ     SC_OPEN
        CMP.B   D7,D0           ; close token
        BEQ     SC_CLOSE
        CMPI.B  #EXITTK,D0      ; EXIT: its FOR/WHILE operand
        BEQ     SC_EXIT         ; is not a loop open (A3 find)
        CMPI.B  #$83,D0         ; DATA: skip to end of line
        BEQ     SC_SKIP
        CMPI.B  #$8F,D0         ; REM: skip to end of line
        BEQ     SC_SKIP
        CMPI.B  #QUOTK,D0       ; ' comment: ditto (R2.7: the
        BEQ     SC_SKIP         ; FOR_SKIP scan missed this tail)
        BRA     SC_NEXT
SC_STR  CMPI.B  #$22,D0         ; closing quote leaves the string;
        BEQ     SC_QOFF         ; a NUL ends it with the line
        TST.B   D0
        BEQ     SC_EOL
        BRA     SC_NEXT
SC_QON  MOVEQ   #1,D5
        BRA     SC_NEXT
SC_QOFF MOVEQ   #0,D5
        BRA     SC_NEXT
SC_OPEN ADDQ.L  #1,D4
        BRA     SC_NEXT
SC_EXIT ADDQ.L  #1,A6           ; skip spaces, then the operand
        MOVE.B  (A6),D0         ; token (SC_NEXT steps past it)
        CMPI.B  #$20,D0
        BEQ     SC_EXIT
        BRA     SC_NEXT
SC_SKIP ADDQ.L  #1,A6           ; REM/DATA/': raw text to the NUL
        TST.B   (A6)
        BNE     SC_SKIP
        BRA     SC_EOLX          ; (A6) is the NUL: handle the line end
SC_EOL  MOVEQ   #0,D5           ; (a string cannot span lines)
SC_EOLX MOVEA.L CURLINP(A5),A0
        MOVEA.L (A0),A0         ; the next line (or the end marker)
        TST.L   (A0)
        BEQ     SC_NF           ; program end: no matching close
        MOVE.L  A0,CURLINP(A5)
        MOVE.W  4(A0),CURLIN(A5)
        LEA     5(A0),A6        ; A6 = text-1 of the new line
        BRA     SC_NEXT
SC_CLOSE CMPI.B #$82,D7         ; NEXT: parse its variable list
        BEQ     SC_NXT
        SUBQ.L  #1,D4           ; WEND: one shallower
        BGT     SC_NEXT          ; not ours yet (SC_NEXT steps
                                ; past the token)
        ADDQ.L  #1,A6           ; ours: A6 past the WEND token,
        MOVEQ   #0,D0           ; on its terminator; Z=1 found
        RTS
SC_NXT  MOVEQ   #0,D3           ; count the NEXT's variables
SC_NX1  ADDQ.L  #1,A6
        MOVE.B  (A6),D0
        CMPI.B  #$20,D0         ; skip spaces
        BEQ     SC_NX1
        TST.B   D0              ; terminator: the list is over
        BEQ     SC_NXD
        CMPI.B  #$3A,D0         ; ':' likewise
        BEQ     SC_NXD
        ADDQ.L  #1,D3           ; a variable: skip its name
SC_NX2  MOVE.B  (A6),D0
        BSR     FS_NAMCH
        BNE     SC_NX3
        ADDQ.L  #1,A6
        BRA     SC_NX2
SC_NX3  MOVE.B  (A6),D0         ; after the name: spaces, then ','
        CMPI.B  #$20,D0
        BNE     SC_NX4
        ADDQ.L  #1,A6
        BRA     SC_NX3
SC_NX4  CMPI.B  #$2C,D0         ; ',' -> another variable follows
        BEQ     SC_NX1
SC_NXD  TST.L   D3              ; a bare NEXT counts once
        BNE     SC_NXC
        MOVEQ   #1,D3
SC_NXC  SUB.L   D3,D4
        BGT     SC_NXCN         ; not ours yet
        MOVEQ   #0,D0           ; ours: A6 sits on the NEXT's
        RTS                     ; terminator; Z=1 found
SC_NXCN TST.B   (A6)            ; not ours: on a NUL, cross the line
        BEQ     SC_EOL          ; first; on ':' just scan on
        BRA     SC_NEXT
SC_NF   MOVEQ   #1,D0           ; Z=0: not found
        RTS
FS_NAMCH MOVE.B D0,D1           ; name char? tested on a copy:
        SUBI.B  #$21,D1         ; the type suffixes ! " # $ %
        CMPI.B  #$04,D1         ; ($21-$25; '"' among them can
        BLS     FN_YES          ; never occur in a NEXT list)
        MOVE.B  D0,D1
        SUBI.B  #$30,D1         ; digits
        CMPI.B  #$09,D1
        BLS     FN_YES
        MOVE.B  D0,D1
        ORI.B   #$20,D1         ; letters, either case
        SUBI.B  #$61,D1
        CMPI.B  #$19,D1
        BLS     FN_YES
FN_NO   MOVEQ   #1,D1           ; Z clear: not a name char
        RTS
FN_YES  MOVEQ   #0,D1           ; Z set: a name char
        RTS

;---------------------------------------------------------------------
; WHILE / WEND / EXIT (R2.7).  WHILE frames ride the FORSP
; list in the FOR frame layout (40 bytes, marker $84, FORPNT
; field 0; only +24 CURLIN, +28 CURLINP, +32 resume TXTPTR
; and +36 previous FORSP are live), so WEND's loop-back is
; NX_BACK's shape, EXIT's pop is NX_EXIT's, and RETURN's
; wholesale FORSP restore keeps GOSUB boundaries coherent.
; WHILE evaluates its condition at the head (entry-tested,
; like the FOR entry check): true pushes a frame and runs
; the body; false scans to the matching WEND with SCANLP
; and continues past it.  No WEND is ?WH ERROR (no safety
; valve here, unlike FOR_SKIP).  WEND requires the top
; frame to be a WHILE frame, else ?WE ERROR.  EXIT FOR /
; EXIT WHILE scan to the matching NEXT / WEND and pop
; frames down to the target loop's frame; the target must
; have been pushed since the innermost GOSUB (an EXIT never
; crosses a GOSUB boundary, else ?EX ERROR).
;---------------------------------------------------------------------
WHILEH  MOVE.L  (SP)+,FORRET(A5)    ; park the dispatch return address:
                                ; the frame pushed below would
                                ; bury it (FORH's discipline)
        MOVEA.L A6,A0           ; the frame's resume point is
WH_BK   SUBQ.L  #1,A0           ; this WHILE statement itself:
        CMPI.B  #$20,(A0)       ; back over the spaces FETCH's
        BEQ     WH_BK           ; CHRGET skipped to the WHILE
        SUBQ.L  #1,A0           ; token, then one more (EXEC's
        MOVE.L  A0,D3           ; CHRGET lands on the token)
        BSR     WH_FIND         ; re-entry (via WEND, or a GOTO
                                ; back): discard this statement's
                                ; old frame first, if it is in
                                ; this GOSUB scope (keyed on the
                                ; resume point; see WH_FIND)
        MOVE.L  D3,-(SP)        ; park the resume across FRMEVL
        BSR     CHRGOT          ; re-prime D0 (WH_FIND clobbers
                                ; it; FRMEVL wants the FETCH
                                ; priming: D0 = (A6))
        BSR     FRMEVL          ; condition -> FAC (A6 primed by
                                ; FETCH on the first character)
        BSR     COND_FAC        ; R2.10: Z set = false condition
        BEQ     WH_FALSE
        MOVE.L  A6,-(SP)        ; find the statement terminator
        BSR     DATAN           ; (EXEC proceeds from it into
        MOVE.L  (SP)+,A6        ; the body, as in FORH)
        MOVE.L  (SP)+,D3        ; the resume point
        MOVE.L  FORSP(A5),-(SP)     ; frame +36: previous FORSP
        MOVE.L  D3,-(SP)        ; frame +32: resume TXTPTR (the
                                ; WHILE statement, token-1)
        MOVE.L  CURLINP(A5),-(SP)   ; frame +28
        MOVE.L  CURLIN(A5),-(SP)    ; frame +24
        CLR.L   -(SP)           ; frame +8..+23 (step/limit
        CLR.L   -(SP)           ; images, unused: zeroed to
        CLR.L   -(SP)           ; keep the 40-byte layout)
        CLR.L   -(SP)
        CLR.W   -(SP)           ; frame +6 pad word
        CLR.L   -(SP)           ; frame +2: FORPNT = 0 (no var)
        MOVE.B  #$84,-(SP)      ; frame +0: the WHILE marker
        MOVE.L  SP,FORSP(A5)
        MOVEA.L FORRET(A5),A0       ; EXEC proceeds into the body
        JMP     (A0)
WH_FALSE BSR    DATAN           ; A6 := the statement terminator
        MOVE.B  #WHILTK,D6      ; scan WHILE .. WEND
        MOVE.B  #WENDTK,D7
        BSR     SCANLP
        BNE     WHERR           ; no WEND: ?WH ERROR
        ADDQ.L  #4,SP           ; drop the parked resume
        MOVEA.L FORRET(A5),A0       ; EXEC continues past the WEND
        JMP     (A0)
; WH_FIND -- discard the WHILE frame whose resume point is
; D3, if one is on the FORSP list *in the current GOSUB
; scope*.  The scope limit (the same boundary EX_FIND uses)
; is what lets a WHILE-bearing subroutine be re-entered
; recursively: the inner entry pushes a fresh frame instead
; of discarding the outer one (discarding it also reused
; its slot, which made EX_FIND's boundary comparison report
; the inner frame as "at the boundary" -- ?EX in BCOMP's
; recursive-descent parser, R2.7 Batch A3).  FOR keeps the
; original's cross-scope discard (same-variable discipline);
; WHILE is this dialect's own statement, so its frames are
; scope-local, matching EXIT's boundary rule.  A topmost
; frame is popped with its stack bytes reclaimed (the WEND
; re-entry path: this is what keeps a long loop's stack
; flat); a buried frame is unlinked only (FORH's discipline).
; Clobbers A0, A2, A3, D0.
WH_FIND MOVEA.L GOSUBSP(A5),A0
        CMPA.L  #STACKTOP,A0
        BEQ     WHF_B0
        MOVEA.L 4(A0),A0        ; boundary: the saved FORSP
        BRA     WHF_GO
WHF_B0  LEA     STACKTOP,A0     ; no GOSUB: every frame eligible
WHF_GO  MOVEA.L FORSP(A5),A2
        SUBA.L  A3,A3           ; A3 := predecessor (0 = topmost)
WHF_L   CMPA.L  A0,A2
        BEQ     WHF_R           ; reached the boundary
        CMPA.L  #STACKTOP,A2
        BEQ     WHF_R
        CMPI.B  #$84,(A2)
        BNE     WHF_NX
        CMP.L   32(A2),D3
        BEQ     WHF_FD
WHF_NX  MOVEA.L A2,A3
        MOVEA.L 36(A2),A2
        BRA     WHF_L
WHF_FD  MOVE.L  A3,D0
        BNE     WHF_UL
        MOVEA.L (SP)+,A0        ; topmost: pop and reclaim (the
        MOVE.L  36(A2),FORSP(A5)    ; reclaim discards this return
        LEA     40(A2),SP       ; slot, so leave by jump)
        JMP     (A0)
WHF_UL  MOVE.L  36(A2),36(A3)   ; buried: unlink only
WHF_R   RTS
WENDH   MOVEA.L FORSP(A5),A2
        CMPA.L  #STACKTOP,A2
        BEQ     WEERR           ; no frames: ?WE ERROR
        CMPI.B  #$84,(A2)
        BNE     WEERR           ; top frame is not a WHILE frame
        MOVE.L  24(A2),CURLIN(A5)   ; loop back to the WHILE
        MOVE.L  28(A2),CURLINP(A5)  ; statement (the frame stays;
        MOVEA.L 32(A2),A6       ; WHILEH discards it on entry)
        BSR     CHRGET          ; A6 onto the WHILE token, then
        BRA     FT_WHILE        ; dispatch it directly: EXEC's
                                ; terminator convention cannot
                                ; express "statement start"
                                ; (the byte before the token is
                                ; the line number's low byte)
EXITH   MOVE.L  (SP),NEXTRET(A5)    ; park the dispatch return (the
                                ; pop below resets SP, as in
                                ; NEXTH)
        CMPI.B  #$81,D0         ; FOR token?
        BEQ     EX_FOR
        CMPI.B  #WHILTK,D0      ; WHILE token?
        BEQ     EX_WHILE
        BRA     SNERR           ; EXIT of anything else: ?SN
EX_FOR  MOVEQ   #0,D1           ; find a FOR frame
        BSR     EX_FIND
        BNE     EXERR           ; none eligible: ?EX ERROR
        MOVE.L  A2,FORRET(A5)       ; park the target frame (SCANLP
                                ; preserves A2, but DATAN may
                                ; not -- FORRET is free here)
        BSR     DATAN           ; A6 := the statement terminator
        MOVEA.L FORRET(A5),A2
        MOVE.B  #$81,D6         ; scan FOR .. NEXT
        MOVE.B  #$82,D7
        BSR     SCANLP
        BNE     EXERR           ; frame but no NEXT: ?EX ERROR
        BRA     EX_POP
EX_WHILE MOVEQ  #1,D1           ; find a WHILE frame
        BSR     EX_FIND
        BNE     EXERR
        MOVE.L  A2,FORRET(A5)
        BSR     DATAN
        MOVEA.L FORRET(A5),A2
        MOVE.B  #WHILTK,D6      ; scan WHILE .. WEND
        MOVE.B  #WENDTK,D7
        BSR     SCANLP
        BNE     WHERR           ; frame but no WEND: ?WH ERROR
EX_POP  MOVE.L  36(A2),FORSP(A5)    ; pop the target frame and any
        LEA     40(A2),SP       ; above it (NX_EXIT's shape);
        MOVEA.L NEXTRET(A5),A0      ; A6 sits past the close token
        JMP     (A0)            ; EXEC continues there
; EX_FIND -- find the topmost eligible loop frame.  In: D1.B
; = 0 for a FOR frame (marker $81/$82/$83), 1 for a WHILE
; frame ($84).  Eligible = pushed since the innermost GOSUB
; (above the FORSP that GOSUB frame saved).  Out: Z=1 and
; A2 = the frame; Z=0 none.  Clobbers A0, D0.
EX_FIND MOVEA.L GOSUBSP(A5),A0
        CMPA.L  #STACKTOP,A0
        BEQ     EXF_B0
        MOVEA.L 4(A0),A0        ; boundary: the saved FORSP
        BRA     EXF_GO
EXF_B0  LEA     STACKTOP,A0     ; no GOSUB: every frame eligible
EXF_GO  MOVEA.L FORSP(A5),A2
EXF_L   CMPA.L  A0,A2
        BEQ     EXF_NF          ; reached the boundary
        CMPA.L  #STACKTOP,A2
        BEQ     EXF_NF
        MOVE.B  (A2),D0
        TST.B   D1
        BNE     EXF_W
        CMPI.B  #$84,D0         ; FOR wanted: any marker but
        BNE     EXF_FD          ; $84 is a FOR frame
        BRA     EXF_NX
EXF_W   CMPI.B  #$84,D0         ; WHILE wanted
        BEQ     EXF_FD
EXF_NX  MOVEA.L 36(A2),A2
        BRA     EXF_L
EXF_FD  MOVEQ   #0,D0           ; Z=1: found
        RTS
EXF_NF  MOVEQ   #1,D0           ; Z=0: none
        RTS

;=====================================================================
; M5a -- GOSUB/RETURN, the string heap (temp descriptor stack,
; GETSPA/GARBAG), string assignment, concatenation and comparison,
; and FRE.  Everything here follows the original's algorithms
; (string.s / flow2.s / misc1.s / misc2.s in the mist64 map);
; descriptors are DSCLEN (6) bytes here (4-byte pointer at +0,
; length byte at +4, pad at +5) where the original's are 3, and
; descriptor ADDRESSES ride in FAC+4..7 as a longword.
;=====================================================================

;---------------------------------------------------------------------
; GOSUB / RETURN -- the original keeps the return context on the
; CPU stack and finds it by scanning for the GOSUB token; the
; scan does not translate (this stack also holds 4-byte return
; addresses), so -- the same redesign as M3's FOR -- frames are
; linked through GOSUBSP instead.  A frame is 20 bytes
; (R2.12: the unread $8D00 marker word, a relic of the
; original's token scan, is gone; was 22 bytes):
;   +0  previous GOSUBSP (long)   +4  saved FORSP (long)
;   +8  CURLINP (long)            +12 CURLIN+OLDLIN (long)
;   +16 resume TXTPTR (long)
; The resume TXTPTR points AT the ':' or NUL that ended the
; GOSUB statement; RETURN restores it and returns into EXEC,
; which processes the terminator.  The FETCH dispatch return
; address is dropped when the frame is pushed (GOTOH does the
; same), and RETURN discards everything above the frame --
; including FOR frames opened inside the subroutine, whose
; FORSP comes back from the frame, exactly as the original's
; stack reset behaves.  The original's CHKMEM stack check has
; no counterpart here (the sim stack is deep); noted in the
; M5a memo.
;---------------------------------------------------------------------
GOSUBH  CMPI.B  #$2A,D0         ; R2.6 b4: '*' is a label
        BEQ   GSB_LBL           ; target (LBLRES leaves the
        BSR     LINGET          ; target line -> LINNUM
        BRA   GSBSK
GSB_LBL BSR   LBLRES
GSBSK   MOVE.B  (A6),D1         ; scan to the statement terminator
        BEQ   GSBF              ; (GOTOH's GTOSK scan, verbatim)
        CMPI.B  #$3A,D1
        BEQ   GSBF
        BSR     CHRGET
        BRA   GSBSK
GSBF    ADDQ.L  #4,SP           ; drop the FETCH return address
        MOVE.L  A6,-(SP)        ; resume TXTPTR (at the terminator)
        MOVE.L  CURLIN(A5),-(SP)    ; CURLIN+OLDLIN
        MOVE.L  CURLINP(A5),-(SP)
        MOVE.L  FORSP(A5),-(SP)
        MOVE.L  GOSUBSP(A5),-(SP)   ; previous head
        MOVE.L  SP,GOSUBSP(A5)
        BSR     FNDLIN
        BNE     USERR           ; no such line: ?US ERROR
        MOVE.W  LINNUM(A5),CURLIN(A5)
        MOVE.L  A0,CURLINP(A5)
        LEA     5(A0),A6
        BRA     FETCH
RETURNH MOVE.L  (SP)+,GOSRET(A5)    ; park the return into EXEC (the
                                ; frame restore rewrites SP)
        MOVE.L  GOSUBSP(A5),D0
        CMPI.L  #STACKTOP,D0
        BEQ     RGERR           ; no GOSUB in progress: ?RG ERROR
        MOVEA.L D0,A0           ; frame base
        MOVE.L  0(A0),GOSUBSP(A5)
        MOVE.L  4(A0),FORSP(A5)
        MOVE.L  8(A0),CURLINP(A5)
        MOVE.L  12(A0),CURLIN(A5)   ; CURLIN+OLDLIN together
        MOVEA.L 16(A0),A6       ; resume TXTPTR
        LEA     20(A0),SP       ; discard the frame and everything
                                ; pushed inside the subroutine
        MOVE.L  GOSRET(A5),-(SP)
        RTS                     ; return into EXEC

;---------------------------------------------------------------------
; GETSPA -- allocate D0.W bytes at the bottom of string space
; (FRETOP grows down).  Out: FRESPC = the block's address.
; On shortage, run GARBAG once and retry; still short is
; ?OM ERROR.  (The original carries the "already collected"
; state in DATAFLG's high bit across the retry; GCSW is the
; same flag, kept local to this routine.)
;---------------------------------------------------------------------
GETSPA  MOVEQ   #0,D1
        MOVE.W  D0,D1           ; D1 = length, zero-extended
        CLR.B   GCSW(A5)
GS_TRY  MOVE.L  FRETOP(A5),D2
        SUB.L   D1,D2
        CMP.L   STREND(A5),D2
        BCS   GS_FAIL           ; new top would cross STREND
        MOVE.L  D2,FRETOP(A5)
        MOVE.L  D2,FRESPC(A5)
        RTS
GS_FAIL TST.B   GCSW(A5)
        BNE     OMERR
        MOVE.B  #$80,GCSW(A5)
        MOVE.L  D1,-(SP)        ; GARBAG clobbers D1: park length
        BSR     GARBAG
        MOVE.L  (SP)+,D1
        BRA     GS_TRY

;---------------------------------------------------------------------
; GARBAG -- collect the string space.  One collector (C1,
; 2026-11-23, design study redesign-gc-design-2026-11-23.md;
; the original mark-style collector it used to fall back to
; was retired in R2.10 stage 3, 2026-12-17, when the window
; split below removed the overflow that needed it):
; FRETOP restarts at the string-space ceiling (MEMSIZ minus
; PSPRESV, R2.6a item 3) and GCNEW packs every live string
; flush against it, highest data address first -- exactly
; the moves, in exactly the order, the original collector
; performed, so the final layout (and every FRE value and
; descriptor pointer) is unchanged.  Descriptor owners
; scanned: the temp descriptor stack, the simple variables,
; and string array elements; the scan order and candidate
; rule match the original's.  A descriptor is a candidate
; for a window [GCLOW, GCHIGH) when its string is non-empty
; and its data pointer lies in the window.  The full window
; is [STREND, FRETOP): the STREND floor excludes program-
; text literals, the FRETOP ceiling excludes blocks already
; packed (and anything outside string space).
;
; Window split (R2.10 stage 3): the work list holds GCLCAP
; entries, so a window whose live set overflows it is not
; collected at all (nothing has moved yet -- the build scan
; only lists); instead GCLOW rises to the window midpoint
; and the upper half is retried.  A window that fits is
; radix-sorted by data pointer and swept highest-first,
; FRETOP dropping as blocks pack; the loop then restarts
; from the full window [STREND, FRETOP) for whatever is
; still unmoved below.  A window with no candidates at all
; proves the range above it empty too (see the invariant
; at GN_ZERO), so GCHIGH drops to GCLOW and the search
; continues below; only a candidate-free full window ends
; the collection.  Overflow and empty-window steps at
; least halve the address range under search, and every
; sweep (or tie move) strictly shrinks the unmoved set --
; moved descriptors point at or above the new FRETOP and
; never re-enter a window -- so the loop terminates.
;
; Why the layout is the single-pass layout: windows are
; collected in descending address order (a sweep only ever
; takes the highest unmoved candidates: everything at or
; above GCHIGH is already packed or proven empty, and
; everything below GCLOW waits for a later round), and
; inside a window the sort makes the sweep strictly
; descending, so the sequence of block moves is the same
; descending-pointer sequence a one-shot collection (or
; the original collector) performs, with the same BLTU
; destination rule at each step.  A tie group (several
; descriptors sharing one data pointer; PUTSTR's copy rule
; makes it unreachable without descriptor surgery) shares
; one pointer, hence always falls in one window and is
; never split: the sweep moves the block once and updates
; every sharer -- the one sanctioned deviation from the
; original, which updated only the last-scanned sharer and
; re-packed the stale block once per extra sharer.  The
; pathological case, a tie group alone overflowing the
; list, narrows to a one-address window [P, P+1) and is
; handled at GN_TIE with the same move-once/update-all
; rule and the same winner (last-scanned sharer, whose
; length the sweep would have used).  In a POKE-crafted
; state with overlapping blocks the window loop re-derives
; candidacy from the current FRETOP each round, exactly as
; the original's per-pass pointer < FRETOP test did; in
; every reachable state (live blocks disjoint inside
; string space) all three collectors coincide.
;---------------------------------------------------------------------
GARBAG  MOVE.L  MEMSIZ(A5),FRETOP(A5)
        SUB.L   #PSPRESV,FRETOP(A5) ; R2.6a item 3: stop at the
                                ; string-space ceiling (the
                                ; PUSH/POP store reserve)
        MOVE.L  FRETOP(A5),FRESPC(A5)
        BSR     GCNEW
        CMPI.B  #$FF,VALTYP(A5)     ; R2.12: FAC holds a string
        BNE.S   GB_R            ; image COPY; a move above updated
        MOVEA.L FACDSC(A5),A0       ; the owning descriptor, so
        MOVE.L  (A0),FAC(A5)        ; refresh the image from it
        MOVE.L  4(A0),FAC+4(A5)     ; (the one refresh point: every
        MOVE.W  #$00FF,FAC+6(A5)    ; other path keeps the descriptor
GB_R    RTS                     ; address and re-reads it)

; GC_ADD -- one descriptor owner during a window build.
; Entry: A1 = slot start, D4.W = descriptor offset within
; the slot, D5.L = slot stride; GCIDX always advances by
; the stride.  A candidate (non-empty, data pointer in
; [GCLOW, GCHIGH)) is appended to the work list as
; {data pointer, descriptor address}; once the list is
; full the overflow flag is set instead and the scan runs
; on (the window is abandoned unmoved and retried narrower,
; so the partial list is never read).  Clobbers D0/D1/A0.
GC_ADD  MOVE.L  GCIDX(A5),D0
        ADD.L   D5,D0
        MOVE.L  D0,GCIDX(A5)
        TST.W   4(A1,D4.W)      ; length word (either byte set)
        BEQ   GC_RTS            ; empty string: never a candidate
        MOVE.L  0(A1,D4.W),D0   ; data pointer
        CMP.L   GCHIGH(A5),D0
        BCC   GC_RTS            ; at/above the window top
        CMP.L   GCLOW(A5),D0
        BCS   GC_RTS            ; below the window floor
        TST.B   GCOVF(A5)
        BNE   GC_RTS            ; list full already: scan on
        MOVE.L  GCCNT(A5),D1
        CMP.L   #GCLCAP,D1
        BCC   GA_OVF            ; this one would overflow the list
        MOVEA.L GCAPP(A5),A0
        MOVE.L  D0,(A0)+        ; data pointer
        MOVE.L  A1,D1
        ADD.L   D4,D1           ; descriptor address = slot+offset
        MOVE.L  D1,(A0)+
        MOVE.L  A0,GCAPP(A5)
        ADDQ.L  #1,GCCNT(A5)
        RTS
GA_OVF  MOVE.B  #$80,GCOVF(A5)
GC_RTS  RTS

; GC_TFD / GC_TUP -- the GN_TIE scans' per-descriptor
; steps, same entry and cursor contract as GC_ADD.
; GC_TFD records the descriptor address of every candidate
; in GCAPP, so the last one standing is the tie group's
; winner (last-scanned, as the sweep's stable sort would
; have picked).  GC_TUP rewrites every descriptor still
; pointing at GCLOW (the tie pointer P) to the destination
; parked in GCCNT.  Both clobber D0/D1.
GC_TFD  MOVE.L  GCIDX(A5),D0
        ADD.L   D5,D0
        MOVE.L  D0,GCIDX(A5)
        TST.W   4(A1,D4.W)      ; length word (either byte set)
        BEQ   GC_RTS
        MOVE.L  0(A1,D4.W),D0   ; data pointer
        CMP.L   GCHIGH(A5),D0
        BCC   GC_RTS
        CMP.L   GCLOW(A5),D0
        BCS   GC_RTS
        MOVE.L  A1,D0
        ADD.L   D4,D0           ; descriptor address
        MOVE.L  D0,GCAPP(A5)
        RTS
GC_TUP  MOVE.L  GCIDX(A5),D0
        ADD.L   D5,D0
        MOVE.L  D0,GCIDX(A5)
        TST.W   4(A1,D4.W)      ; length word (either byte set)
        BEQ   GC_RTS
        MOVE.L  0(A1,D4.W),D0   ; data pointer
        CMP.L   GCLOW(A5),D0
        BNE   GC_RTS            ; not a sharer of P
        MOVE.L  GCCNT(A5),D0    ; the destination
        MOVE.L  D0,0(A1,D4.W)
        RTS

; GCSCAN -- the three descriptor scans, in the original's
; order (temp descriptors, simple variables, string array
; elements), calling the per-descriptor step in A2
; (GC_ADD for a window build, GC_TFD/GC_TUP for GN_TIE).
; A2 survives the scans: the steps clobber only D0/D1/A0
; and the scan bodies D0/D4/D5/A1.  Clobbers D0/D1/D4/D5/
; A0/A1; GCIDX/GCEND are the cursors.
GCSCAN  PEA     TMPDSC(A5)
        MOVE.L  (SP)+,GCIDX(A5); scan 1: temp descriptors
GC_T1   MOVE.L  GCIDX(A5),D0
        CMP.L   TEMPPT(A5),D0
        BEQ   GC_T2
        MOVEA.L GCIDX(A5),A1
        MOVEQ   #0,D4           ; descriptor offset in slot: 0
        MOVEQ   #DSCLEN,D5      ; slot stride
        JSR     (A2)
        BRA   GC_T1
GC_T2   MOVE.L  VARTAB(A5),GCIDX(A5)    ; scan 2: simple variables
GC_V1   MOVE.L  GCIDX(A5),D0
        CMP.L   ARYTAB(A5),D0
        BEQ   GC_T3
        MOVEA.L GCIDX(A5),A1
        MOVE.B  (A1),D0         ; the original's CHECK_SIMPLE_
        BMI   GC_VB             ; VARIABLE test, on the port's name
        MOVE.B  1(A1),D0        ; encoding: first byte's high bit
        BPL   GC_VB             ; set = integer; second byte's high
        MOVEQ   #8,D4           ; bit clear = FP; else a string,
        MOVEQ   #16,D5          ; descriptor at slot+8, stride 16
        JSR     (A2)            ; (R2.6a item 5 record widths)
        BRA   GC_V1
GC_VB   MOVE.L  GCIDX(A5),D0
        ADD.L   #16,D0
        MOVE.L  D0,GCIDX(A5)
        BRA   GC_V1
GC_T3   MOVE.L  ARYTAB(A5),GCIDX(A5)    ; scan 3: array elements.
GC_A1   MOVE.L  GCIDX(A5),D0        ; Only string arrays hold
        CMP.L   STREND(A5),D0       ; descriptors; the name encoding
        BEQ.S   GC_SDONE          ; tells the type as in scan 2
        MOVEA.L GCIDX(A5),A1        ; (first byte marked = integer,
        MOVE.L  8(A1),D0        ; second byte clear = FP, else
                                ; string).  GCEND := the next
        MOVE.L  GCIDX(A5),GCEND(A5)     ; block's base.
        ADD.L   D0,GCEND(A5)
        MOVE.B  (A1),D0
        BMI   GC_AX             ; integer array: no descriptors
        MOVE.B  1(A1),D0
        BPL   GC_AX             ; FP array: no descriptors
        MOVEQ   #0,D0           ; string array: step the cursor
        MOVE.B  12(A1),D0       ; to the first element (header
        ADD.L   D0,D0           ; is 14 bytes since item 5)
        ADD.L   #14,D0
        ADD.L   D0,GCIDX(A5)
GC_AE   MOVE.L  GCIDX(A5),D0
        CMP.L   GCEND(A5),D0
        BCC   GC_A1             ; block done (cursor = next base)
        MOVEA.L GCIDX(A5),A1
        MOVEQ   #0,D4           ; descriptor offset in element: 0
        MOVEQ   #8,D5           ; element stride (8-byte slot)
        JSR     (A2)            ; advances the cursor by 8
        BRA   GC_AE
GC_AX   MOVE.L  GCEND(A5),GCIDX(A5)
        BRA   GC_A1
GC_SDONE RTS

;---------------------------------------------------------------------
; GCNEW -- the window collector.  Called from GARBAG with
; FRETOP = FRESPC = the string-space ceiling; returns with
; the collection complete (D0 = 0).  Each round builds the
; candidate list for the window [GCLOW, GCHIGH):
;   overflow: nothing has moved; narrow the window (or, at
;     width 1, take the GN_TIE path) and retry.
;   empty: no candidates in the window; drop GCHIGH to
;     GCLOW and search below, unless this was the full
;     window, which ends the collection.
;   fits: stable LSD radix sort (radix 256, 3 passes over
;     pointer bytes 0..2; bits 24..31 are zero in every
;     string-space address) into ascending pointer order,
;     ping-ponging between the two list halves -- stability
;     keeps scan order inside a tie group, so the first
;     group member the sweep meets is the last-scanned
;     sharer -- then sweep from the highest pointer down,
;     performing the original's move (same BLTU call, same
;     destination rule) per distinct pointer and updating
;     the whole tie group to the one destination.  Restart
;     from the full window afterwards, unless the window
;     floor was STREND (then the invariant at GN_ZERO
;     proves nothing unmoved remains).
; Register contract: identical to the original GARBAG's.
; D3/D6/D7/A3/A4 are saved and restored (DIM holds D3 across
; the call); all other work uses registers the original
; already clobbers (D0/D1/D2/D4/D5/A0/A1/A2).
;---------------------------------------------------------------------
GCNEW   MOVE.L  D3,-(SP)
        MOVE.L  D6,-(SP)
        MOVE.L  D7,-(SP)
        MOVE.L  A3,-(SP)
        MOVE.L  A4,-(SP)
GN_RST  MOVE.L  STREND(A5),GCLOW(A5)    ; full window:
        MOVE.L  FRETOP(A5),GCHIGH(A5)   ; [STREND, FRETOP)
GN_WIN  CLR.L   GCCNT(A5)
        MOVE.L  #GCLIST,GCAPP(A5)
        CLR.B   GCOVF(A5)
        LEA     GC_ADD,A2
        BSR     GCSCAN
        TST.B   GCOVF(A5)
        BNE     GN_OVF          ; live set too large: narrow
        MOVE.L  GCCNT(A5),D7    ; S = live descriptor count
        BEQ     GN_ZERO         ; window empty
        MOVEA.L #GCLIST,A3      ; sort source half
        MOVE.L  #GCLCAP,D0
        ASL.L   #3,D0           ; half size = GCLCAP entries * 8
        MOVEA.L A3,A4
        ADDA.L  D0,A4           ; sort destination half
        MOVEQ   #3,D6           ; pass byte offset (3, 2, 1)
GN_PASS LEA     GCCTAB,A0       ; zero the count table
        MOVE.W  #256,D0
GN_Z    CLR.W   (A0)+
        SUBQ.W  #1,D0
        BNE     GN_Z
        MOVEA.L A3,A0           ; count this pass's byte
        MOVE.L  D7,D1
GN_C    MOVEQ   #0,D0
        MOVE.B  0(A0,D6.W),D0
        ADD.W   D0,D0
        LEA     GCCTAB,A1
        ADDQ.W  #1,0(A1,D0.W)
        LEA     8(A0),A0
        SUBQ.L  #1,D1
        BNE     GN_C
        LEA     GCCTAB,A0       ; counts -> start positions
        MOVEQ   #0,D1
        MOVE.W  #256,D2
GN_P    MOVE.W  (A0),D0
        MOVE.W  D1,(A0)+
        ADD.W   D0,D1
        SUBQ.W  #1,D2
        BNE     GN_P
        MOVEA.L A3,A0           ; scatter (stable: source order
        MOVE.L  D7,D1           ; is preserved inside a bucket)
GN_S    MOVEQ   #0,D0
        MOVE.B  0(A0,D6.W),D0
        ADD.W   D0,D0
        LEA     GCCTAB,A1
        MOVEQ   #0,D2
        MOVE.W  0(A1,D0.W),D2   ; bucket's next free position
        ADDQ.W  #1,0(A1,D0.W)
        MOVEA.L A4,A2
        ASL.L   #3,D2           ; position -> byte offset
        ADDA.L  D2,A2
        MOVE.L  (A0)+,(A2)+     ; copy {pointer, descriptor}
        MOVE.L  (A0)+,(A2)+
        SUBQ.L  #1,D1
        BNE     GN_S
        MOVE.L  A3,D0           ; swap the halves
        MOVEA.L A4,A3
        MOVEA.L D0,A4
        SUBQ.W  #1,D6
        CMP.W   #1,D6
        BCC     GN_PASS
        MOVEA.L A3,A4           ; sweep: A4 walks down from the
        MOVE.L  D7,D0           ; top entry of the sorted list
        ASL.L   #3,D0
        ADDA.L  D0,A4
GN_W1   CMPA.L  A3,A4
        BEQ.S     GN_WEND         ; window packed
        LEA     -8(A4),A4       ; next entry (highest remaining)
        MOVE.L  (A4),D6         ; P = its data pointer
        MOVEA.L 4(A4),A0        ; the tie group's winner
        MOVEQ   #0,D2           ; descriptor (last-scanned)
        MOVE.W  4(A0),D2        ; its length word (+4 low, +5
        ROR.W   #8,D2           ; high: swap into value order)
        MOVE.L  FRETOP(A5),D3
        SUB.L   D2,D3           ; destination start
        MOVEA.L D6,A0           ; BLTU in: A0 = source start,
        MOVE.L  D6,D0           ; A1 = source end, D0 = shift
        ADD.L   D2,D0
        MOVEA.L D0,A1
        MOVE.L  D3,D0
        SUB.L   D6,D0
        BSR     BLTU            ; (clobbers A1/A2/D1)
        MOVE.L  D3,FRETOP(A5)
        MOVEA.L A4,A2           ; update the whole tie group
GN_W2   MOVEA.L 4(A2),A0
        MOVE.L  D3,(A0)         ; descriptor := destination
        CMPA.L  A3,A2
        BEQ     GN_W1           ; group reached the list base
        MOVE.L  -8(A2),D0
        CMP.L   D6,D0
        BNE     GN_W1           ; next entry is another block
        LEA     -8(A2),A2
        MOVEA.L A2,A4
        BRA     GN_W2
GN_WEND MOVE.L  GCLOW(A5),D0
        CMP.L   STREND(A5),D0
        BEQ.S     GN_DONE         ; window floor was STREND: the
                                ; sweep packed everything below
                                ; GCHIGH and the invariant
                                ; covers [GCHIGH, FRETOP), so
                                ; nothing unmoved remains --
                                ; no confirming rescan needed
        BRA     GN_RST          ; narrowed window: restart full
                                ; for whatever waits below
GN_ZERO MOVE.L  GCLOW(A5),D0
        CMP.L   STREND(A5),D0
        BEQ.S     GN_DONE         ; full window empty: collected.
                                ; (Invariant: no unmoved
                                ; candidate sits in [GCHIGH,
                                ; FRETOP) -- true at GN_RST,
                                ; preserved by narrowing, and
                                ; this step extends the proven-
                                ; empty range down to GCLOW.)
        MOVE.L  D0,GCHIGH(A5)   ; search below the empty window
        MOVE.L  STREND(A5),GCLOW(A5)
        BRA     GN_WIN
GN_OVF  MOVE.L  GCHIGH(A5),D0
        SUB.L   GCLOW(A5),D0    ; window width (>= 1: overflow
        CMPI.L  #2,D0           ; needs a candidate inside)
        BCS     GN_TIE          ; width 1: one shared pointer
        LSR.L   #1,D0           ; upper half: GCLOW := midpoint
        ADD.L   D0,GCLOW(A5)    ; (width >= 2, so it rises)
        BRA     GN_WIN
GN_TIE  LEA     GC_TFD,A2       ; width-1 overflow: > GCLCAP
        BSR     GCSCAN          ; sharers of P = GCLOW; GCAPP
                                ; ends as the winner descriptor
        MOVEA.L GCAPP(A5),A0
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; the winner's length word
        ROR.W   #8,D2           ; (+4 low, +5 high)
        MOVE.L  FRETOP(A5),D3
        SUB.L   D2,D3           ; destination start
        MOVE.L  D3,GCCNT(A5)    ; park it for GC_TUP (GCCNT is
                                ; dead once the build is over)
        MOVEA.L GCLOW(A5),A0    ; BLTU in: A0 = P, A1 = P+len,
        MOVE.L  GCLOW(A5),D0    ; D0 = destination - P
        ADD.L   D2,D0
        MOVEA.L D0,A1
        MOVE.L  D3,D0
        SUB.L   GCLOW(A5),D0
        BSR     BLTU            ; (clobbers A1/A2/D1)
        MOVE.L  D3,FRETOP(A5)
        LEA     GC_TUP,A2       ; every sharer := destination
        BSR     GCSCAN
        BRA     GN_RST
GN_DONE MOVEQ   #0,D0           ; collected
        MOVE.L  (SP)+,A4
        MOVE.L  (SP)+,A3
        MOVE.L  (SP)+,D7
        MOVE.L  (SP)+,D6
        MOVE.L  (SP)+,D3
        RTS

;---------------------------------------------------------------------
; STRINI -- make room for a string of D0.W bytes and stage its
; descriptor in DSCBUF; DSCPNT remembers FACDSC (the operand
; the caller is about to free with FRETMP).  FAC ends holding
; the DSCBUF image with FACDSC = DSCBUF (R2.12).
; MOVSTR -- copy D2.W bytes from A0 to A1, advancing FRESPC by
; the count (the original's MOVSTR/MOVSTR1 side effect; CAT's
; second copy lands right behind the first because of it).
;---------------------------------------------------------------------
STRINI  MOVE.L  FACDSC(A5),DSCPNT(A5)
        MOVE.B  D0,DSCBUF+4(A5)     ; length word: low at +4,
        MOVE.W  D0,D1               ; high at +5 (D1 is GETSPA's)
        LSR.W   #8,D1
        MOVE.B  D1,DSCBUF+5(A5)
        BSR     GETSPA
        MOVE.L  FRESPC(A5),DSCBUF(A5)
        MOVE.W  #$00FF,DSCBUF+6(A5) ; pad 0, type $FF: slot-shaped
        MOVE.L  DSCBUF(A5),FAC(A5)  ; FAC := the DSCBUF image
        MOVE.L  DSCBUF+4(A5),FAC+4(A5)
        PEA     DSCBUF(A5)
        MOVE.L  (SP)+,FACDSC(A5)    ; owner identity: DSCBUF
        MOVE.B  #$FF,VALTYP(A5)
        RTS
MOVSTR  MOVE.W  D2,D0           ; count rides in D0 (D2 is the loop)
        BRA   MS_2
MS_1    MOVE.B  (A0)+,(A1)+
MS_2    SUBQ.W  #1,D2
        BCC   MS_1
        ADD.L   D0,FRESPC(A5)       ; FRESPC += original count
        RTS

;---------------------------------------------------------------------
; The temp descriptor stack (PUTNEW/FRETMS/FRETMP/FREFAC).
; PUTNEW pushes the descriptor staged in DSCBUF (the original
; pushes FAC's own bytes; DSCBUF is this port's staging, see
; the ZP notes), loads FAC with the slot image and FACDSC
; with the slot address (R2.12).  A full
; stack (NUMTMP=3 in use) is ?ST ERROR (FORMULA TOO COMPLEX).
; FRETMS releases the slot only if it is the LAST temp pushed;
; FRETMP additionally pops the string space when the freed
; temp's data starts exactly at FRETOP, and returns the
; descriptor's contents (D2.W = length, A1 = data pointer).
; FREFAC is FRETMP on the descriptor in FAC+4.
;---------------------------------------------------------------------
PUTNEW  MOVE.L  TEMPPT(A5),D0
        PEA     TMPDSC+24(A5)
        MOVE.L  (SP)+,D1
        CMP.L   D1,D0
        BEQ     STERR           ; all 3 temp slots in use: ?ST
        MOVEA.L D0,A0
        MOVE.L  DSCBUF(A5),(A0)
        MOVE.W  DSCBUF+4(A5),4(A0)  ; length word (both bytes)
        MOVE.W  #$00FF,6(A0)        ; pad 0, type $FF (producers
                                ; stage only +0..+5; STRING$'s
                                ; fill byte rides DSCBUF+6 and
                                ; is normalised away here)
        MOVE.L  (A0),FAC(A5)        ; FAC := the slot image
        MOVE.L  4(A0),FAC+4(A5)
        MOVE.L  D0,FACDSC(A5)       ; owner identity: the temp slot
        MOVE.B  #$FF,VALTYP(A5)     ; R2.10: the string type code
                                ; (PUTNEW is the choke point every
                                ; string producer exits through)
        MOVE.L  D0,LASTPT(A5)
        ADDQ.L  #DSCLEN,D0
        MOVE.L  D0,TEMPPT(A5)
        RTS
FRETMS  CMPA.L  LASTPT(A5),A0       ; entry: A0 = descriptor address
        BNE   FRM_RTS           ; not the last temp: Z=0, done
        MOVE.L  A0,TEMPPT(A5)       ; release: TEMPPT steps back over
        MOVE.L  A0,D1           ; it and LASTPT over the previous
        SUBQ.L  #DSCLEN,D1
        MOVE.L  D1,LASTPT(A5)
        MOVEQ   #0,D1           ; Z=1: released
FRM_RTS RTS
FRETMP  MOVEQ   #0,D2           ; entry: A0 = descriptor address
        MOVE.W  4(A0),D2        ; out: D2.W = length word
        ROR.W   #8,D2           ; (+4 low, +5 high), A1 = data
        MOVEA.L (A0),A1
        BSR     FRETMS
        BNE   FRT_RTS           ; not released: no space pop
        CMPA.L  FRETOP(A5),A1       ; data starts at FRETOP? then it
        BNE   FRT_RTS           ; was the newest allocation: pop
        ADD.L   D2,FRETOP(A5)       ; it back (FRETOP += length)
FRT_RTS RTS
FREFAC  MOVEA.L FACDSC(A5),A0       ; R2.12: the owner identity
        BRA     FRETMP

;---------------------------------------------------------------------
; PUTSTR -- string LET's store (the original's PUTSTR).  Entry:
; FORPNT = the target variable's value address, FACDSC = the
; source descriptor address.  If the source string's data is
; in string space (>= FRETOP) AND its descriptor is a
; variable's (>= VARTAB), copy the data into fresh space
; first: GARBAG updates only ONE descriptor per data block,
; so two variables must never share one.  Otherwise (a temp
; descriptor, or data outside string space such as a program
; literal) the variable simply takes the descriptor over,
; releasing the temp slot if there is one.
;---------------------------------------------------------------------
PUTSTR  MOVE.L  FACDSC(A5),DSCPNT(A5)   ; source descriptor (a ZP slot:
        MOVEA.L DSCPNT(A5),A0       ; GETSPA/GC cannot clobber it)
        MOVE.L  (A0),D0         ; source data pointer
        CMP.L   FRETOP(A5),D0
        BCS.S   PS_TAKE           ; below string space: share it
        CMPA.L  VARTAB(A5),A0
        BCS.S   PS_TAKE           ; a temp descriptor: take it over
        MOVEQ   #0,D0           ; copy path: allocate, then copy
        MOVE.W  4(A0),D0        ; length word (the source
        ROR.W   #8,D0           ; descriptor is a variable's, so
        BSR     GETSPA          ; a GC inside GETSPA updates it
        MOVE.L  FRESPC(A5),STRNG1(A5)   ; in place; re-read it
        MOVEA.L DSCPNT(A5),A2       ; afterwards)
        MOVEQ   #0,D2
        MOVE.W  4(A2),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A2),A0         ; source data (current address)
        MOVEA.L STRNG1(A5),A1       ; destination block
        BSR     MOVSTR
        MOVEA.L FORPNT(A5),A1       ; variable descriptor := the copy
        MOVE.W  4(A2),4(A1)         ; length word (both bytes)
        MOVE.L  STRNG1(A5),(A1)
        MOVE.W  #$00FF,6(A1)        ; slot: pad 0, type $FF
        RTS
PS_TAKE MOVEA.L DSCPNT(A5),A0
        BSR     FRETMS          ; release the temp slot, if any
        MOVEA.L DSCPNT(A5),A0
        MOVEA.L FORPNT(A5),A1
        MOVE.W  4(A0),4(A1)         ; length word (both bytes)
        MOVE.L  (A0),(A1)
        MOVE.W  #$00FF,6(A1)        ; slot: pad 0, type $FF
        RTS

;---------------------------------------------------------------------
; CAT -- string concatenation, entered from EV_OPDEC with the
; left operand in FAC (owner identity in FACDSC).  Follows
; the original's CAT step for step: the left descriptor
; address rides the CPU stack across FRM_ELEMENT (a nested
; CAT in parentheses needs STRNG1 for itself), the total
; length is checked (>65535 is ?LS ERROR, R2.12), STRINI
; allocates the
; result and remembers the right descriptor in DSCPNT, the
; left data is copied in (MOVINS), the right temp is freed
; (FRETMP -- whose A1/D2 outputs feed the second copy,
; MOVSTR1), the left temp is freed, and the result descriptor
; is pushed with PUTNEW.  Control returns to the evaluator's
; operator scan (EV_OP), as the original jumps to FRMEVL2.
;---------------------------------------------------------------------
CAT     MOVE.L  FACDSC(A5),-(SP)    ; left descriptor address
        BSR     FRM_ELEMENT     ; right operand -> FAC
        BSR     CHKSTR          ; ?TM ERROR if it is numeric
        MOVE.L  (SP)+,STRNG1(A5)    ; left descriptor address
        MOVEA.L STRNG1(A5),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; left length word
        ROR.W   #8,D0
        MOVEQ   #0,D1
        MOVE.W  FAC+4(A5),D1    ; right length word (the FAC
        ROR.W   #8,D1           ; image; a GC during the right
                                ; evaluation refreshed it)
        ADD.W   D1,D0
        BCS     LSERR           ; total over 65535: STRING TOO LONG
        BSR     STRINI          ; allocate; DSCPNT := right desc;
                                ; result descriptor staged in DSCBUF
        MOVEA.L STRNG1(A5),A0       ; copy the left data in (MOVINS)
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A0
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR          ; FRESPC advances past the left part
        MOVEA.L DSCPNT(A5),A0       ; free the right temp; A1/D2 now
        BSR     FRETMP          ; hold its data pointer and length
        MOVEA.L A1,A0           ; copy the right data in (MOVSTR1)
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR
        MOVEA.L STRNG1(A5),A0       ; free the left temp
        BSR     FRETMP
        BSR     PUTNEW          ; result descriptor -> temp stack
        BRA     EV_OP

;---------------------------------------------------------------------
; STRCMP -- string RELOPS.  Entered from RELOPS with the right
; operand's descriptor in FACDSC and the left's in ARGDSC (both
; already type-checked by CHKVAL/CPRSTR).  The original frees
; the right temp first (FREFAC) and parks its data pointer and
; length on the stack, then frees the left (FRETMP) and
; compares: byte by byte over the shorter length, the first
; differing byte decides; a prefix tie is decided by length.
; The outcome uses the numeric path's encoding (1 = left <
; right, 0 = equal, $FF = left > right) and its mask mapping
; (REL_T, duplicated here at SC_MAP).
;---------------------------------------------------------------------
STRCMP  BSR     FREFAC          ; right: D2.W = length, A1 = data
        MOVE.L  A1,-(SP)
        MOVE.W  D2,-(SP)
        MOVEA.L ARGDSC(A5),A0       ; left descriptor
        BSR     FRETMP          ; left: D2.W = length, A1 = data
        MOVE.W  (SP)+,D3        ; D3 = right length
        MOVEA.L (SP)+,A0        ; A0 = right data
        MOVE.W  D2,D4           ; D4 = min(left, right) length
        CMP.W   D3,D4
        BLS   SC_N
        MOVE.W  D3,D4
SC_N    MOVE.W  D4,D5           ; D5 = bytes left to compare
SC_LP   TST.W   D5
        BEQ   SC_LEN
        MOVE.B  (A1)+,D0
        CMP.B   (A0)+,D0
        BNE   SC_NE
        SUBQ.W  #1,D5
        BRA   SC_LP
SC_NE   BCS   SC_LT             ; left byte < right byte
        MOVEQ   #-1,D0          ; left byte > right byte
        BRA   SC_MAP
SC_LEN  CMP.W   D3,D2           ; prefix tie: length decides
        BEQ   SC_EQ
        BCS   SC_LT             ; left shorter: left < right
        MOVEQ   #-1,D0
        BRA   SC_MAP
SC_LT   MOVEQ   #1,D0
        BRA   SC_MAP
SC_EQ   MOVEQ   #0,D0
SC_MAP  MOVEQ   #4,D1           ; the REL_T mapping: outcome 1 ->
        CMPI.B  #1,D0           ; mask bit 4, 0 -> 2, $FF -> 1
        BEQ   SC_T
        MOVEQ   #2,D1
        TST.B   D0
        BEQ   SC_T
        MOVEQ   #1,D1
SC_T    AND.B   CPRMASK(A5),D1
        BNE   SC_TRUE
        MOVEQ   #0,D0
        BRA   SC_F
SC_TRUE MOVEQ   #-1,D0
SC_F    BRA     FLOAT_BYTE      ; FAC := -1 (true) or 0 (false)

;---------------------------------------------------------------------
; FRE -- FREFN: free the argument's temp if it is a string,
; run GARBAG, and float FRETOP-STREND.  Phase 1 floated it as
; a SIGNED word through GIVAYF, verbatim from the original
; (values over 32767 came out negative: FRE(0) was 61436,
; reported as -4100).  R1 deviation, deliberate: in the A1
; space the count reaches 129020, where the signed-word
; artifact stops being a quirk and becomes a wrong answer --
; FRE is how programs (ASM.BAS included) check space.  The
; full unsigned 32-bit count goes through UFLOAT instead.
;---------------------------------------------------------------------
FREFN   TST.B   VALTYP(A5)
        BPL   FRF_1             ; numeric argument: nothing to free
        BSR     FREFAC
FRF_1   BSR     GARBAG
        MOVE.L  FRETOP(A5),D0
        SUB.L   STREND(A5),D0
        BRA     UFLOAT

;=====================================================================
; M5b -- DATA/READ/RESTORE, INPUT, ON...GOTO/GOSUB, STOP/CONT,
; GET.  The INPUT/READ pair shares the original's single item
; engine (INLOOP in the original): one pointer walks the
; variable list (A6, saved in VARTXT while the data side is
; active) and INPPTR walks the data -- a line in BUF for INPUT,
; the DATA statements for READ.  INPFLG selects the flavour:
; 0 = INPUT, $80 = READ (the original encodes READ as a
; negative flag byte too).  Invariant, as in the original:
; INPPTR always points AT a terminator (',' ':' or NUL) that
; precedes the next datum; for INPUT it starts at the ','
; sentinel planted in BUFM1.
;=====================================================================

;---------------------------------------------------------------------
; ERRDIR -- INPUT and GET are illegal in direct mode (the
; original's ERRDIR): CURLIN = $FFFF is ?ID ERROR.
;---------------------------------------------------------------------
ERRDIR  MOVE.W  CURLIN(A5),D0
        CMPI.W  #$FFFF,D0
        BEQ     IDERR
        RTS

;---------------------------------------------------------------------
; RESTOR / RESTORE -- DATPTR := TXTTAB-1 ("before the first
; line").  RESTORE with trailing garbage is a no-op, like CLR.
;---------------------------------------------------------------------
RESTOR  MOVE.L  TXTTAB(A5),D0
        SUBQ.L  #1,D0
        MOVE.L  D0,DATPTR(A5)
        RTS
RESTOREH TST.B  D0
        BEQ     RES_DO
        CMPI.B  #$3A,D0
        BEQ     RES_DO
        CMPI.B  #ELSEK,D0
        BNE     RES_RTS
RES_DO  BSR     RESTOR
RES_RTS RTS

;---------------------------------------------------------------------
; BRKGO -- the CTRL-C break (M5g).  BRKCHK branches here with
; A6 at the current statement boundary and CURLIN naming the
; line that owns it.  Mirrors the original's STOPC (and this
; port's STP_DO below): in a program, save the continue
; context -- OLDTXT := A6, OLDLIN/OLDCIP alongside -- then
; print BREAK IN <line> and go to READY.  The resume mode
; follows A6's position, exactly the distinction FETCH's own
; boundary save makes: at a ':' or NUL terminator (reached
; from EXEC) CONTMD=0 (CONT resumes through EXEC); at text-1
; of the current line (reached from FETCH, e.g. a GOTO loop)
; CONTMD=1 (CONT resumes through FETCH).  In direct mode
; nothing is saved and only BREAK prints (the original's
; DIRIS path, like STOPH).  Never returns; READY resets the
; stack, so the abandoned BSR return address is harmless.
;---------------------------------------------------------------------
BRKGO   MOVE.W  CURLIN(A5),D0
        CMPI.W  #$FFFF,D0
        BEQ.S     BRK_PRT         ; direct: no save (DIRIS)
        MOVE.L  A6,OLDTXT(A5)
        MOVE.W  D0,OLDLIN(A5)
        MOVE.L  CURLINP(A5),OLDCIP(A5)
        CLR.B   CONTMD(A5)          ; at a terminator: resume via EXEC
        MOVEA.L CURLINP(A5),A0
        LEA     5(A0),A0        ; text-1 of the current line
        CMPA.L  A0,A6
        BNE     BRK_PRT
        MOVE.B  #1,CONTMD(A5)       ; at text-1: resume via FETCH
BRK_PRT BSR     CRDO            ; the STP_BRK print sequence:
        LEA     BRKTXT(PC),A0   ; "BREAK"
        BSR     STROUT
        MOVE.W  CURLIN(A5),D0
        CMPI.W  #$FFFF,D0
        BEQ.S     BRK_OUT         ; direct: no IN-line suffix
        LEA     INTXT(PC),A0
        BSR     STROUT
        MOVE.B  #$20,D0
        BSR     MONCOUT
        MOVEQ   #0,D0
        MOVE.W  CURLIN(A5),D0
        BSR     PRTDEC
BRK_OUT BRA     READY

;---------------------------------------------------------------------
; STOP -- save the continue context (OLDTXT at the terminator
; after STOP, CONTMD=0), print BREAK and go to READY.  The
; original shares this code with END (STOPC); ENDH above does
; the same save without the BREAK text.  Trailing garbage
; makes STOP a no-op (the original's CONTRT return), and in
; direct mode nothing is saved but BREAK still prints.
;---------------------------------------------------------------------
STOPH   TST.B   D0
        BEQ     STP_DO
        CMPI.B  #$3A,D0
        BEQ     STP_DO
        CMPI.B  #ELSEK,D0
        BNE.S   STP_RTS
STP_DO  MOVE.W  CURLIN(A5),D0
        CMPI.W  #$FFFF,D0
        BEQ.S     STP_BRK         ; direct: no save (DIRIS)
        MOVE.L  A6,OLDTXT(A5)
        MOVE.W  D0,OLDLIN(A5)
        MOVE.L  CURLINP(A5),OLDCIP(A5)
        CLR.B   CONTMD(A5)          ; CONT resumes via EXEC
STP_BRK BSR     CRDO
        LEA     BRKTXT(PC),A0   ; "BREAK"
        BSR     STROUT
        MOVE.W  CURLIN(A5),D0       ; in a program, the original's
        CMPI.W  #$FFFF,D0       ; ENDCON->ERRFIN tail appends the
        BEQ.S     STP_OUT         ; INPRT suffix (" IN  20"); direct
        LEA     INTXT(PC),A0    ; mode skips it, like ERROR does
        BSR     STROUT
        MOVE.B  #$20,D0         ; (LINPRT's leading space, as in
        BSR     MONCOUT         ; ERROR's suffix)
        MOVEQ   #0,D0
        MOVE.W  CURLIN(A5),D0
        BSR     PRTDEC
STP_OUT ADDQ.L  #4,SP           ; drop the FETCH dispatch return
        BRA     READY
STP_RTS RTS

;---------------------------------------------------------------------
; CONT -- resume where STOP/END (CONTMD=0: OLDTXT at a
; terminator, resume via EXEC) or the last statement boundary
; (CONTMD=1: OLDTXT one byte before a statement, resume via
; FETCH -- the INPUT-empty-line and ran-off-the-end cases)
; left off.  OLDTXT = 0 (boot, NEW, CLEAR, RUN, any error)
; is ?CN ERROR.  Trailing garbage makes CONT a no-op, as in
; the original (CONTRT).
; Deviation: READY resets FORSP/GOSUBSP (a port convention
; since M3), so a STOP inside a FOR loop or subroutine can
; be CONTinued into the following statements, but the loop /
; return context is gone; the original preserves its whole
; stack.  Straight-line STOP/CONT is exact.
;---------------------------------------------------------------------
CONTH   TST.B   D0
        BEQ     CT_DO
        CMPI.B  #$3A,D0
        BNE.S     CT_RTS
CT_DO   TST.L   OLDTXT(A5)
        BEQ     CNERR           ; nothing to continue
        MOVE.W  OLDLIN(A5),CURLIN(A5)
        MOVE.L  OLDCIP(A5),CURLINP(A5)
        MOVEA.L OLDTXT(A5),A6
        ADDQ.L  #4,SP           ; drop the FETCH dispatch return
        TST.B   CONTMD(A5)
        BNE     CT_F
        BRA     EXEC
CT_F    BRA     FETCH
CT_RTS  RTS

;---------------------------------------------------------------------
; ON -- ON <byte> GOTO|GOSUB n1,n2,...  The value is a byte
; (GETBYT: outside 0..255 is ?IQ ERROR).  The list is walked
; with LINGET: the value-th number dispatches through GOTOH /
; GOSUBH (whose entry state -- A6/D0 on the first digit -- is
; arranged by the CHRGET before the branch); value 0 or a
; value past the end of the list falls through to the next
; statement (RTS into EXEC with A6 at the terminator).
;---------------------------------------------------------------------
ONH     BSR     FRMNUM          ; the selector -> FAC
        BSR     GETBYTE         ; D2.B = value; D0 = current char
        MOVE.B  D0,D6           ; D6 = the GOTO/GOSUB token
        CMPI.B  #$89,D6         ; GOTO token
        BEQ     ON_OK
        CMPI.B  #$8D,D6         ; GOSUB token
        BNE     SNERR
ON_OK   MOVE.B  D2,D7           ; D7 = countdown (LINGET and the
                                ; FP core leave D6/D7 alone)
ON_LOOP SUBQ.B  #1,D7
        BEQ.S     ON_GO           ; this item is the target
        BSR     CHRGET          ; step past the token (first
                                ; time) or the ',' (later)
        CMPI.B  #$2A,D0         ; R2.6 b4: a label item is
        BEQ   ON_SKL            ; skipped by name, not number
        BSR     LINGET          ; skip the number; D0 = term.
        BRA   ON_CK
ON_SKL  BSR   LBL_SKIP          ; skip the name; D0 = term.
ON_CK   CMPI.B  #$2C,D0         ; ',' -> another item follows
        BEQ     ON_LOOP
        RTS                     ; fell off the list: next stmt
ON_GO   BSR     CHRGET          ; step to the target's first digit
        CMPI.B  #$8D,D6
        BEQ     ON_GSB
        BRA     GOTOH           ; (drops the dispatch return)
ON_GSB  BRA     GOSUBH          ; (likewise)

;---------------------------------------------------------------------
; QINLIN -- type "? " and read a line into BUF (the original's
; QINLIN: OUTQST + OUTSPC + INLIN).
;---------------------------------------------------------------------
QINLIN  MOVE.B  #$3F,D0         ; '?'
        BSR     OUTDO
        MOVE.B  #$20,D0
        BSR     OUTDO
        BRA     INLIN           ; D0.W = length; RTS via INLIN

;---------------------------------------------------------------------
; INPUT -- optional prompt literal, then "? " and a line,
; then the shared INLOOP over the variable list.  The first
; line being empty is the original's STPEND path: execution
; stops silently at READY, and FETCH's statement-boundary
; save (CONTMD=1) lets CONT re-run this very statement.
; ?REDO FROM START (a bad item terminator in INPUT mode)
; restarts the whole statement from INPST, prompt included,
; as the original restarts through NEWSTT from OLDTXT.
;---------------------------------------------------------------------
INPUTH  CMPI.B  #$23,D0         ; stage 2: '#' first is the spaced
        BEQ   INPDIV            ; form INPUT #n,... -- divert to
                                ; the file handler BEFORE the
                                ; direct-mode ban: INPUT# follows
                                ; READ's precedent and is legal in
                                ; direct mode ([V]: ?SN stub)
        BSR     ERRDIR          ; direct mode: ?ID ERROR
        MOVE.L  A6,INPST(A5)        ; A6 at the char after the token:
                                ; the REDO restart point
        CLR.B   INPFLG(A5)          ; INPUT flavour
INP_RESTART                     ; ?REDO FROM START lands here
        MOVEA.L INPST(A5),A6
        BSR     CHRGOT          ; D0 = char after the token
        CMPI.B  #$22,D0         ; '"' -> a prompt literal
        BNE.S     INP_READ
        LEA     1(A6),A1        ; type the literal's characters
INP_PL  MOVE.B  (A1),D0
        BEQ.S     INP_PD          ; NUL: unterminated (SYNCHR fails)
        CMPI.B  #$22,D0
        BEQ.S     INP_PD
        BSR     OUTDO
        ADDQ.L  #1,A1
        BRA     INP_PL
INP_PD  MOVEA.L A1,A6           ; at the closing quote (or NUL)
        BSR     CHRGET          ; step past it
        MOVE.B  #$3B,D0         ; ';'
        BSR     SYNCHR          ; required after a prompt
INP_READ BSR    QINLIN          ; "? " and a line into BUF
        TST.B   BUF
        BEQ.S     INP_EMPTY       ; empty first line: stop silently
        MOVE.B  #$2C,BUFM1      ; plant the ',' sentinel at BUF-1
        MOVE.L  #BUFM1,INPPTR(A5)   ; (the original stores 44 there)
        BSR     CHRGOT          ; re-prime D0 at the first variable
                                ; (QINLIN clobbered it; A6 survived)
        BRA.S     INLOOP
INP_EMPTY ADDQ.L #4,SP          ; drop the FETCH dispatch return
        BRA     READY

;---------------------------------------------------------------------
; READ -- the same INLOOP with the READ flavour: the data
; side is DATPTR and exhaustion searches for the next DATA
; statement (FNDDATA).  READ is legal in direct mode (the
; original has no ERRDIR here).
;---------------------------------------------------------------------
READH   MOVE.B  #$80,INPFLG(A5)     ; READ flavour (negative, as the
                                ; original's BIT tests expect)
        MOVE.L  DATPTR(A5),INPPTR(A5)
        ; fall through into INLOOP (A6/D0 primed by FETCH; a BRA
        ; to the next instruction would encode with displacement
        ; 0, which asm68k-py mis-encodes -- the M5a lesson)

;---------------------------------------------------------------------
; INLOOP -- the shared INPUT/READ item engine (the original's
; INLOOP..VAREND).  Per variable: PTRGET (create mode), park
; the list pointer in VARTXT, switch to the data side, fetch
; one item, assign it, validate the item terminator, then
; look for ',' in the variable list.
;---------------------------------------------------------------------
INLOOP  CMPI.B  #$41,D0         ; a variable starts with a letter
        BCS     SNERR           ; (the original's PTRGET check)
        CMPI.B  #$5A,D0
        BHI     SNERR
        MOVEQ   #1,D5           ; create the variable if needed
        BSR     PTRGET
        MOVE.L  VARPNT(A5),FORPNT(A5)   ; assignment target (PUTSTR / the
                                ; numeric store both use FORPNT)
        MOVE.L  A6,VARTXT(A5)       ; park the variable-list pointer
        MOVEA.L INPPTR(A5),A6       ; switch to the data side
        MOVE.B  (A6),D0         ; the byte INPPTR points at is a
        BEQ.S     IN_NEED         ; terminator by invariant: NUL or
        CMPI.B  #$3A,D0         ; ':' means "no item here yet"
        BEQ.S     IN_NEED
        BRA.S     DATBK1          ; ',' (or the sentinel): item next
IN_NEED BSR     NEEDDATA        ; INPUT: "?? " + another line;
                                ; READ: find the next DATA
        ; fall through into DATBK1 (see PRSG2's note on BRA)
DATBK1  BSR     CHRGET          ; D0/A6 = first character of item
        TST.B   VALTYP(A5)
        BMI.S     STRITEM
        BSR     INPFIN          ; numeric item -> FAC
        BSR     INPASSIGN_NUM   ; store it (FORPNT, INTFLG-aware)
        BRA.S     STRDN2
STRITEM BSR     INPSTR          ; string item -> FAC (a temp)
        BSR     PUTSTR          ; assign it (FORPNT)
        ; fall through into STRDN2 (see READH's note on BRA)
STRDN2  BSR     CHRGOT          ; the item's terminator must be
        BEQ.S     TRMOK           ; NUL or ':' ...
        CMPI.B  #$2C,D0         ; ... or ','
        BEQ.S     TRMOK
        BRA.S     TRMNOK          ; anything else is bad data
TRMOK   MOVE.L  A6,INPPTR(A5)       ; the data pointer rests here
        MOVEA.L VARTXT(A5),A6       ; back to the variable list
        BSR     CHRGOT
        BEQ.S   VAREND          ; terminator: list exhausted
        CMPI.B  #$2C,D0         ; ',' -> another variable
        BEQ.S   INL_NXT
        CMPI.B  #ELSEK,D0       ; ELSE: list exhausted too
        BNE     SNERR           ; (the original's CHKCOM)
        BRA.S   VAREND          ; (EXCOL owns the ELSE dispatch;
                                ; 2026-12-07 smoke fix)
INL_NXT BSR     CHRGET          ; prime the next name
        BRA     INLOOP
TRMNOK  TST.B   INPFLG(A5)          ; bad data: INPUT retries, READ errs
        BMI.S     TMN_READ
        LEA     TRYAGN(PC),A0   ; "?REDO FROM START"
        BSR     STROUT
        BSR     CRDO
        BRA     INP_RESTART     ; re-run the whole INPUT statement
TMN_READ MOVE.W DATLIN(A5),CURLIN(A5)   ; the error is reported in the
        BRA     SNERR           ; DATA line, as in the original
VAREND  TST.B   INPFLG(A5)
        BMI.S     VE_READ
        MOVEA.L INPPTR(A5),A0       ; INPUT: unused data on the line?
        TST.B   (A0)
        BEQ.S     VE_OUT          ; NUL: clean end
        LEA     EXIGNT(PC),A0   ; "?EXTRA IGNORED"
        BSR     STROUT
        BSR     CRDO
VE_OUT  RTS                     ; back into EXEC
VE_READ MOVE.L  INPPTR(A5),DATPTR(A5)   ; READ: put the data pointer away
        RTS

;---------------------------------------------------------------------
; NEEDDATA -- the item fetch found a terminator where a
; datum should be.  INPUT reads another line: an extra '?'
; (making the prompt "?? ") and QINLIN, and the data pointer
; restarts at the BUF sentinel.  READ searches forward for
; the next DATA statement (FNDDATA).  Either way, returns
; with A6 positioned so DATBK1's CHRGET lands on the first
; character of the item (the DATA token, or BUFM1).
;---------------------------------------------------------------------
NEEDDATA TST.B  INPFLG(A5)
        BMI.S   FNDDATA         ; READ flavour.  (BRA, not BSR:
                                ; FNDDATA's RTS returns into
                                ; INLOOP's fall-through)
        BGT     FCERR           ; stage 2: INPFLG = 1 is the file
                                ; flavour (INPUT#): running out of
                                ; line is past-end, ?FC -- there is
                                ; no console to prompt for more
        MOVE.B  #$3F,D0         ; the extra '?'
        BSR     OUTDO
        BSR     QINLIN          ; "? " and the continuation line
        MOVE.L  #BUFM1,INPPTR(A5)
        LEA     BUFM1,A6
        RTS

;---------------------------------------------------------------------
; FNDDATA -- search forward for the next DATA statement.
; Entry: A6 = the data pointer, at a ':' or NUL inside the
; program, or at TXTTAB-1 (before the first line, where
; DATLIN need not be valid).  Statements are skipped with
; DATAN (quote-aware); every line entered updates DATLIN.
; Exit: A6 at the DATA token.  Running off the end of the
; program is ?OD ERROR.  (The original's DATLOP.)
;---------------------------------------------------------------------
FNDDATA MOVE.L  TXTTAB(A5),D0
        SUBQ.L  #1,D0           ; TXTTAB-1 ?
        CMP.L   A6,D0
        BEQ.S     FD_FIRST
        MOVE.B  (A6),D0
        BEQ.S   FD_NEXTL        ; NUL: leave this line
        MOVEA.L A6,A4           ; ':': the next statement starts
        ADDQ.L  #1,A4           ; right after it, same line
        BRA.S   FD_SCAN         ; (DATLIN already names the line)
FD_FIRST MOVEA.L TXTTAB(A5),A4      ; the first line
        TST.L   (A4)
        BEQ     ODERR           ; no program at all
        MOVE.W  4(A4),DATLIN(A5)
        LEA     6(A4),A4        ; its first statement
        BRA.S   FD_SCAN
FD_NEXTL MOVE.L A6,D0           ; the next line starts at the
        ADDQ.L  #1,D0           ; first even address past this
        MOVE.L  D0,D1           ; line's terminating NUL (line
        ANDI.L  #$00000001,D1   ; starts are even; at most one
        BEQ     FD_NL1          ; pad byte follows the NUL)
        ADDQ.L  #1,D0
FD_NL1  MOVEA.L D0,A4
        TST.L   (A4)
        BEQ     ODERR           ; the end marker: out of data
        MOVE.W  4(A4),DATLIN(A5)
        LEA     6(A4),A4
FD_SCAN MOVE.B  (A4),D0         ; R2.6 closing: skip blanks at
        CMPI.B  #$20,D0         ; the statement start -- a line
        BNE.S   FD_CHK            ; body may now open with the
        ADDQ.L  #1,A4           ; preserved indent run (and a
        BRA   FD_SCAN           ; ':' may always have been
FD_CHK  CMPI.B  #$83,(A4)       ; followed by blanks); the
        BEQ.S     FD_FOUND        ; original's scan reads through
                                ; CHRGET, which skips them
        MOVEA.L A4,A6
        BSR     DATAN           ; skip this statement; A6 ends
                                ; at its ':' or NUL
        MOVE.B  (A6),D0
        BEQ     FD_NEXTL
        MOVEA.L A6,A4           ; ':' -> the next statement
        ADDQ.L  #1,A4
        BRA     FD_SCAN
FD_FOUND MOVEA.L A4,A6          ; A6 at the DATA token
        RTS

;---------------------------------------------------------------------
; INPFIN -- FIN with the original's leading-sign handling.
; The evaluator's FIN leaves a leading '-' to the unary
; operator machinery, but DATA/INPUT text is raw (never
; tokenized), and the original's FIN itself consumes a
; leading '-' or '+' (SGNFLG -> NEGOP at FINQNG).  INPFIN
; restores that for the item parser.
;---------------------------------------------------------------------
INPFIN  CMPI.B  #$2D,D0         ; '-'
        BEQ.S     INF_N
        CMPI.B  #$2B,D0         ; '+'
        BEQ.S   INF_P
        BRA     FIN
INF_N   BSR     CHRGET
        BSR     FIN
        TST.B   VALTYP(A5)          ; R2-M1 (D10): an INT magnitude
        BEQ   NEGOP             ; negates in FACINT; a code-4 INT
        NEG.L   FACINT(A5)          ; also flips its shadow (NEGOP),
        CMPI.B  #1,VALTYP(A5)   ; a lazy code-1 INT (&H) has no
        BEQ.S   INF_R             ; shadow to flip
        BRA     NEGOP
INF_R   RTS
INF_P   BSR     CHRGET
        BRA     FIN

;---------------------------------------------------------------------
; INPSTR -- scan one string item on the data side and build
; its descriptor as a temp (PUTNEW), ready for PUTSTR.
; Entry: A6/D0 = the item's first character.  A quoted item
; runs to its closing quote (or NUL); an unquoted item runs
; to ',', ':' or NUL -- leading spaces were already skipped
; by DATBK1's CHRGET, trailing spaces are data, exactly as
; in the original's STRLT2 use.  Exit: A6 at the terminator
; (unquoted) or one past the closing quote (quoted), which
; is where STRDN2 validates from.  Data below TXTTAB lives
; in BUF and is copied into string space first (the next
; line read would overwrite it); program text is shared.
;---------------------------------------------------------------------
INPSTR  MOVE.L  A6,STRNG1(A5)       ; provisional start (unquoted)
        CMPI.B  #$22,D0         ; '"' ?
        BNE.S   IS_U
        ADDQ.L  #1,STRNG1(A5)       ; quoted: start past the quote
        LEA     1(A6),A1
        MOVEQ   #0,D2           ; length
IS_Q1   MOVE.B  (A1),D1
        BEQ.S   IS_BUILD        ; NUL: unterminated; resume at NUL
        CMPI.B  #$22,D1
        BEQ.S     IS_QQ           ; closing quote
        ADDQ.L  #1,A1
        ADDQ.W  #1,D2
        BRA     IS_Q1
IS_QQ   ADDQ.L  #1,A1           ; resume one past the quote
        BRA.S   IS_BUILD
IS_U    MOVEA.L A6,A1           ; unquoted: scan from A6
        MOVEQ   #0,D2
IS_U1   MOVE.B  (A1),D1
        BEQ.S   IS_BUILD        ; NUL
        CMPI.B  #$2C,D1
        BEQ.S   IS_BUILD        ; ','
        CMPI.B  #$3A,D1
        BEQ.S     IS_BUILD        ; ':'
        ADDQ.L  #1,A1
        ADDQ.W  #1,D2
        BRA     IS_U1
IS_BUILD MOVE.L A1,-(SP)        ; park the resume position (the
                                ; build below clobbers A1)
        MOVE.L  STRNG1(A5),D0
        CMP.L   TXTTAB(A5),D0
        BCC.S   IS_SHARE        ; program text: share in place
        MOVE.W  D2,-(SP)        ; BUF data: copy into string space
        MOVEQ   #0,D0
        MOVE.W  D2,D0
        BSR     STRINI          ; DSCBUF := {len, fresh block}
        MOVE.W  (SP)+,D2
        MOVEA.L STRNG1(A5),A0
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR
        BRA.S   IS_PUSH
IS_SHARE MOVE.B D2,DSCBUF+4(A5)     ; staged descriptor: length
        MOVE.W  D2,D0           ; word (an item fits the line /
        LSR.W   #8,D0           ; DATA statement, but stage both
        MOVE.B  D0,DSCBUF+5(A5)     ; bytes regardless), pointer
        MOVE.L  STRNG1(A5),DSCBUF(A5)
IS_PUSH BSR     PUTNEW          ; push it as a temp; FAC/FACDSC set
        MOVEA.L (SP)+,A6        ; the resume position
        RTS

;---------------------------------------------------------------------
; INPASSIGN_NUM -- store the FAC number into the variable at
; FORPNT: ST_SLOT for a floating target, STO_INT32 for an
; integer (%) target -- LET's two stores, shared (R2-M1, D5;
; READ/DATA items arrive via INPFIN, whose FIN result carries
; the D1 type, so D10 rides the same paths).
;---------------------------------------------------------------------
INPASSIGN_NUM
        TST.B   INTFLG(A5)
        BMI     STO_INT32       ; RTS via STO_INT32
        MOVEA.L FORPNT(A5),A0
        BRA     ST_SLOT         ; RTS via ST_SLOT

;---------------------------------------------------------------------
; GET -- GET var: one keystroke, never waiting (the original
; reads through its one-character buffer with INPFLG=64).
; No key waiting means numeric 0 / string "".  A numeric
; variable receives the FIN parse of the single character
; (a digit key gives its digit, anything else 0) -- NOT the
; character code; a string variable receives the character
; itself.  GET# (a channel) is not part of Phase 1: the '#'
; simply fails PTRGET's letter check path with ?SN ERROR.
;---------------------------------------------------------------------
GETH    BSR     ERRDIR          ; direct mode: ?ID ERROR
        BSR     CHRGOT          ; ERRDIR clobbered D0 (it loads
                                ; CURLIN there): re-prime the
                                ; current character for PTRGET
        CMPI.B  #$41,D0         ; the variable starts with a letter
        BCS     SNERR
        CMPI.B  #$5A,D0
        BHI     SNERR
        MOVEQ   #1,D5           ; create the variable if needed
        BSR     PTRGET
        MOVE.L  VARPNT(A5),FORPNT(A5)
        BSR     MONPOLKEY       ; M5g: is a character waiting?
                                ; (the pushback slot first, then
                                ; the ACIA; Z=1 means none)
        BEQ.S     GT_NK
        BRA.S     GT_HV           ; D0.B = the character
GT_NK   MOVEQ   #0,D0           ; no key: the NUL character
GT_HV   MOVE.B  D0,GETBUF(A5)
        CLR.B   GETBUF+1(A5)        ; GETBUF = the char + NUL
        TST.B   VALTYP(A5)
        BMI.S   GT_STR
        MOVE.L  A6,-(SP)        ; numeric: parse GETBUF with FIN;
        LEA     GETBUF(A5),A6       ; the statement's A6 (at its
        SUBQ.L  #1,A6           ; terminator) is parked meanwhile
        BSR     CHRGET          ; D0 = the char (or NUL)
        BSR     INPFIN
        BSR     CHRGOT          ; D0 = the terminator FIN stopped
        BEQ.S   GT_ASN          ; at: NUL is fine, and so is ','
        CMPI.B  #$2C,D0         ; (the original's INPUT_MORE
        BEQ.S   GT_ASN          ; accepts both) -- anything else
        MOVE.W  #$FFFF,CURLIN(A5)   ; is the original's GET trap in
        BRA     SNERR           ; INPUTERR: it poisons CURLIN so
                                ; the ?SYNTAX ERROR prints with no
                                ; " IN n" suffix, then SYNERR
GT_ASN  BSR     INPASSIGN_NUM
        MOVEA.L (SP)+,A6
        RTS
GT_STR  MOVE.B  GETBUF(A5),D2
        BEQ.S   GT_E            ; no key: the empty string
        MOVE.W  D2,-(SP)        ; build the character in string
        MOVEQ   #1,D0           ; space, exactly as CHR$ does
        BSR     GETSPA
        MOVE.W  (SP)+,D2
        MOVEA.L FRESPC(A5),A0
        MOVE.B  D2,(A0)
        MOVE.B  #1,DSCBUF+4(A5)
        CLR.B   DSCBUF+5(A5)
        MOVE.L  FRESPC(A5),DSCBUF(A5)
        BRA.S   GT_P
GT_E    CLR.W   DSCBUF+4(A5)        ; length 0 (pointer never read)
        MOVE.L  FRESPC(A5),DSCBUF(A5)
GT_P    BSR     PUTNEW          ; FAC/FACDSC/VALTYP set by PUTNEW
        BRA     PUTSTR          ; assign to FORPNT; RTS via PUTSTR

;=====================================================================
; M5d -- the rest of the math pack and the function table:
; FPWRT (^), SQR, LOG, EXP, SIN/COS/TAN/ATN, RND, the polynomial
; evaluator, POS, PEEK/POKE/WAIT, and the remaining string
; functions (LEN, ASC, VAL, STR$, LEFT$/RIGHT$/MID$).
;
; The algorithms are the original's, step for step, including
; its constant tables (converted from the math pack's RADIX 8
; listing to hex; every constant is the 5-byte ADDPRC form).
; Two port notes:
;  - The original has ONE extension byte (FACOV), living on
;    the FAC side; an ARG field is always [mantissa][0].
;    The port's FADD core consults each operand's own slot
;    (FACOV / ARGEXT), so ARGEXT must be 0 wherever the
;    original's shared-byte semantics are in play (EXP's
;    FSUBT sets FACOV := OLDOV and ARGEXT := 0 -- loading
;    both slots with OLDOV cancels the extension in the
;    subtraction and loses the fraction's low byte).
;  - MOVMF/MOVAF/MOVEF/MOVFA in the original all zero FACOV
;    after the copy/store ("zero it since rounded"); the
;    port's ST_FAC / CP_F2A(R) / CP_A2F do the same.
;=====================================================================

;---------------------------------------------------------------------
; NEGOP_F -- FAC := -FAC, but a zero FAC keeps its positive
; sign: the original's NEGOP tests FACEXP first.  (The
; evaluator's NEGOP performer flips unconditionally; the math
; pack's internal negations all use this form.)
; MOV1F / MOV2F -- FAC -> TEMPF1 / TEMPF2 as slot images,
; rounded at the store (ST_SLOT_FP, R2.12), with FACOV
; cleared (the original's MOVMF side effect).
; FSUB_MEM -- FAC := (packed value at A0) - FAC: load ARG from
; memory, then FSUB_CORE (which flips FACSIGN and recomputes
; SGNCPR from ARISGN).
;---------------------------------------------------------------------
NEGOP_F TST.B   FAC+4(A5)
        BEQ.S   NF_R
        EORI.B  #$FF,FACSIGN(A5)
NF_R    RTS
MOV1F   LEA     TEMPF1(A5),A0
        BRA.S   MOVMF2
MOV2F   LEA     TEMPF2(A5),A0
MOVMF2  BSR     ST_SLOT_FP
        CLR.B   FACOV(A5)
        RTS
FSUB_MEM BSR    LD_ARG
        BRA     FSUB_CORE

;---------------------------------------------------------------------
; POLY / POLYX -- the original's polynomial evaluators.
; A0 points at a table: a degree byte N, then N+1 packed
; constants, HIGHEST degree first.  POLY evaluates
; C0*x^N + C1*x^(N-1) + ... + CN by Horner's rule; POLYX
; evaluates P(x^2)*x (odd polynomials: SIN, ATN, LOG).
; The multiply operand alternation is the original's: the
; first FMULT uses the leading constant, later ones the saved
; argument in TEMPF2.
;---------------------------------------------------------------------
POLYX   MOVE.L  A0,POLYPT(A5)
        BSR     MOV1F           ; TEMPF1 := x
        LEA     TEMPF1(A5),A0
        BSR     FMULT_IMG       ; FAC := x * x
        BSR.S   POLY1
        LEA     TEMPF1(A5),A0
        BRA     FMULT_IMG       ; FAC := P(x^2) * x
POLY    MOVE.L  A0,POLYPT(A5)
POLY1   BSR     MOV2F           ; TEMPF2 := x
        MOVEA.L POLYPT(A5),A0
        MOVE.B  (A0)+,DEGREE(A5)
        MOVE.L  A0,POLYPT(A5)
        BSR     FMULT_MEM       ; FAC := x * C0
POLY2   MOVE.L  POLYPT(A5),D0
        ADDQ.L  #5,D0
        MOVE.L  D0,POLYPT(A5)
        MOVEA.L D0,A0
        BSR     FADD_MEM        ; FAC += C(i)
        SUBQ.B  #1,DEGREE(A5)
        BEQ.S   POLY_R          ; done: no trailing multiply
        LEA     TEMPF2(A5),A0
        BSR     FMULT_IMG       ; FAC *= x
        BRA     POLY2
POLY_R  RTS

;---------------------------------------------------------------------
; MLDEXP -- scale FAC by 2^(S-128): FACEXP := FACEXP + S - 128,
; where D0.B = S (the caller's saved scale byte) and ARISGN
; becomes the result sign.  Out-of-range high is ?OV ERROR;
; zero or negative (or S = 0, the original's entry test) is
; FAC := 0.  (MLDEXP / MULDIV's exponent fixup.)
;---------------------------------------------------------------------
MLDEXP  TST.B   D0
        BEQ     ZERO_FAC        ; S = 0: underflow (tail call)
        MOVEQ   #0,D1
        MOVE.B  FAC+4(A5),D1
        MOVEQ   #0,D2
        MOVE.B  D0,D2
        ADD.W   D2,D1
        SUBI.W  #128,D1         ; R = S + FACEXP - 128
        CMPI.W  #255,D1
        BHI     OVERR
        TST.W   D1
        BLE     ZERO_FAC        ; R <= 0: underflow to zero
        MOVE.B  D1,FAC+4(A5)
        MOVE.B  ARISGN(A5),FACSIGN(A5)
        RTS

;---------------------------------------------------------------------
; LOG -- natural log.  FAC <= 0 is ?IQ ERROR (the original's
; FCERR).  LN(F*2^N) = (N + LOG2(F)) * LN(2), with F reduced
; to [0.5,1) and LOG2(F) from the POLYX approximation of
; (F-SQR(.5))/(F+SQR(.5)) -- computed by the original's own
; detour: 1 - SQR(2)/(F+SQR(.5)).
; FINLOG -- FAC += the integer in D0.W (LOG's N), shaped
; exactly like the original: the sum's other operand is the
; rounded FAC in ARG with NO extension byte.
;---------------------------------------------------------------------
LOG_FN  BSR     SIGN_FAC
        BEQ     IQERR           ; LOG(0)
        BMI     IQERR           ; LOG of a negative
        MOVEQ   #0,D7
        MOVE.B  FAC+4(A5),D7
        SUBI.W  #128,D7         ; N = FACEXP - 128
        MOVE.W  D7,-(SP)
        MOVE.B  #$80,FAC+4(A5)        ; F in [0.5,1)
        LEA     SQRHLF(PC),A0
        BSR     FADD_MEM        ; FAC += SQR(0.5)
        LEA     SQRTWO(PC),A0
        BSR     FDIV_MEM        ; FAC := SQR(2) / FAC
        LEA     FONE(PC),A0
        BSR     FSUB_MEM        ; FAC := 1 - FAC
        LEA     LOGCN2(PC),A0
        BSR     POLYX           ; LOG2 approximation
        LEA     NEGHLF(PC),A0
        BSR     FADD_MEM        ; FAC += -1/2
        MOVE.W  (SP)+,D0
        BSR.S   FINLOG          ; FAC += N
        LEA     LOG2C(PC),A0
        BRA     FMULT_MEM       ; FAC *= LN(2)
FINLOG  MOVE.W  D0,-(SP)        ; park N (CP_F2AR clobbers D0)
        BSR     CP_F2AR         ; ARG := FAC (rounded, as MOVAF)
        CLR.B   ARGEXT(A5)          ; MOVAF leaves no extension
        MOVE.W  (SP)+,D0
        BSR     GIVAYF          ; FAC := N (signed)
        MOVE.B  ARISGN(A5),D0       ; SGNCPR := ARG sign xor FAC sign
        MOVE.B  FACSIGN(A5),D1
        EOR.B   D1,D0
        MOVE.B  D0,SGNCPR(A5)
        BRA     FADD_CORE

;---------------------------------------------------------------------
; EXP -- e^x via 2^(x*LOG2(e)): the integer part of
; y = x*LOG2(e) scales the result at the end (MLDEXP); the
; fractional part goes through the POLY approximation of
; 2^(1-frac) evaluated at (INT(y)+1)*LN(2) - y... in the
; original's own arrangement: FAC := -frac(y), POLY, scale.
; The pre-INT extension byte, biased by +$50, is saved in
; OLDOV and restored into BOTH extension slots for the
; fraction subtraction (see the section header note).
; MLDVEX -- the original's overflow/underflow fork: a positive
; argument overflows (?OV ERROR), a negative one underflows
; to zero.
;---------------------------------------------------------------------
EXP_FN  LEA     LOGEB2(PC),A0
        BSR     FMULT_MEM       ; FAC := y = x * LOG2(e)
        MOVE.B  FACOV(A5),D0
        ADDI.B  #$50,D0         ; the rounding bias (ADCI 120 oct)
        BCC.S     EXP_S1
        BSR     INC_FAC_M       ; carried: increment the mantissa
        BNE.S   EXP_S1
        MOVE.B  #$80,FAC(A5)      ; mantissa wrapped (RNDSHF):
        CLR.B   FAC+1(A5)           ; $80000000, exponent + 1
        CLR.B   FAC+2(A5)
        CLR.B   FAC+3(A5)
        CLR.B   FACOV(A5)
        ADDQ.B  #1,FAC+4(A5)
        BEQ     OVERR
EXP_S1  MOVE.B  D0,OLDOV(A5)
        BSR     CP_F2A          ; MOVEF: ARG := y (no rounding)
        CLR.B   FACOV(A5)           ; (the original zeroes FACOV)
        CMPI.B  #136,FAC+4(A5)        ; |y| >= 128 (210 octal): too big
        BCC.S     MLDVEX
        BSR     INTFN           ; FAC := INT(y), INTEGR saved
        MOVE.B  INTEGR(A5),D6       ; the integer's low byte
        MOVE.B  D6,D0
        ADDI.B  #$81,D0
        BEQ.S     MLDVEX          ; INTEGR = 127: overflow
        MOVEQ   #0,D7
        MOVE.B  D6,D7
        ADDI.B  #$80,D7         ; scale byte = INTEGR + 128
        MOVE.W  D7,-(SP)        ; (PHA in the original)
        MOVE.L  FAC(A5),D0          ; R3: swap FAC <-> ARG as two
        MOVE.L  ARG(A5),FAC(A5)     ; longs each (mantissa, control)
        MOVE.L  D0,ARG(A5)
        MOVE.L  FAC+4(A5),D0
        MOVE.L  ARG+4(A5),FAC+4(A5)
        MOVE.L  D0,ARG+4(A5)
        MOVE.B  OLDOV(A5),FACOV(A5)     ; the saved extension rules the
        CLR.B   ARGEXT(A5)          ; fraction subtraction: in the
                                ; original the extension is ONE
                                ; shared byte on the FAC side and
                                ; ARG's field is [mantissa][0] --
                                ; loading ARGEXT with OLDOV too
                                ; made the subtraction cancel it
                                ; (EXP(50) lost f's low byte)
        BSR     FSUB_CORE       ; FAC := y - INT(y)
        BSR     NEGOP_F         ; FAC := -frac
        LEA     EXPCON(PC),A0
        BSR     POLY            ; FAC := 2^(1-frac) approximation
        CLR.B   ARISGN(A5)          ; MLDEXP: result sign positive
        MOVE.W  (SP)+,D0        ; the scale byte
        BRA     MLDEXP
MLDVEX  TST.B   FACSIGN(A5)
        BMI     ZERO_FAC        ; negative: underflow to zero
        BRA     OVERR           ; positive: ?OV ERROR

;---------------------------------------------------------------------
; FPWR -- the ^ performer: ARG = base x, FAC = exponent y.
; (FPWRT.)  y = 0: the result is EXP(0) = 1, by falling into
; EXP with FAC = 0.  x = 0 (y <> 0): the result is 0, even
; for negative y -- the original checks in this order.
; Otherwise x^y = EXP(y * LOG(x)); a negative x is made
; positive for the LOG only when y is an integer, and the
; result is negated when that integer is odd (the parity of
; INTEGR's low byte; INTFN's magnitude form has the same
; low-bit parity as the original's two's complement).
; SQR -- x^0.5 through FPWR (MOVAF, then FAC := 1/2).
;---------------------------------------------------------------------
FPWR    BSR     FAC2FP          ; R2.10: both shadows valid first
        BSR     ARG2FP
        CLR.B   VALTYP(A5)          ; R2-M2 (D2): ^ is always FP
        CLR.B   ARGTYP(A5)
        TST.B   FAC+4(A5)
        BEQ     EXP_FN          ; y = 0 -> 1 (tail)
        TST.B   ARG+4(A5)
        BNE.S   FPW_1
        BRA     ZERO_FAC        ; x = 0 -> 0 (tail)
FPW_1   LEA     TEMPF3(A5),A0
        BSR     ST_SLOT_FP      ; TEMPF3 := y (MOVMF: rounded)
        CLR.B   FACOV(A5)
        CLR.B   FPWNEG(A5)
        MOVE.B  ARISGN(A5),D7       ; MOVFA1's sign byte: x's sign
        TST.B   ARISGN(A5)
        BPL.S   FPW_2           ; x > 0: nothing to check
        BSR     INTFN           ; FAC := INT(y)
        LEA     TEMPF3(A5),A0
        BSR     FCOMP_IMG       ; INT(y) against y (image)
        MOVE.B  D0,D7           ; 0 = integer (x becomes positive
                                ; via MOVFA1), $FF = not (x stays
                                ; negative; LOG will error)
        TST.B   D0
        BNE.S   FPW_2
        MOVE.B  INTEGR(A5),D0       ; INTEGR parity
        ANDI.B  #1,D0
        MOVE.B  D0,FPWNEG(A5)
FPW_2   BSR     CP_A2F          ; FAC := x (MOVFA)
        MOVE.B  D7,FACSIGN(A5)      ; MOVFA1: the sign byte rules
        BSR     LOG_FN          ; FAC := LOG(x)
        LEA     TEMPF3(A5),A0
        BSR     FMULT_IMG       ; FAC := y * LOG(x)
        BSR     EXP_FN          ; FAC := x^y
        TST.B   FPWNEG(A5)
        BEQ.S   FPW_R
        BRA     NEGOP_F         ; odd integer exponent: negate
FPW_R   RTS
SQR_FN  BSR     CP_F2AR         ; MOVAF: ARG := x (rounded)
        LEA     CON_HALF(PC),A0
        BSR     LD_FAC          ; FAC := 0.5
        BRA     FPWR

;---------------------------------------------------------------------
; SIN / COS / TAN / ATN -- the original's range reduction:
; divide by 2*PI, keep the fraction, fold into the first
; quadrant with 1/4-turn arithmetic, and evaluate the odd
; polynomial.  TANSGN (the ZP byte at $13) records the
; quadrant-II/III flip for TAN, exactly as in the original.
; SIN1_PT is a genuine mid-routine entry: TAN's cosine pass
; (COSC) pushes TANSGN as a stand-in for SIN's saved sign and
; enters there, with FAC = |TEMPF1| -- which by then holds
; SIN's polynomial input, because POLYX stored it there.
; That sharing is the original's design, not an accident.
;---------------------------------------------------------------------
COS_FN  LEA     PI2(PC),A0
        BSR     FADD_MEM        ; FAC += PI/2
        ; fall into SIN_FN
SIN_FN  BSR     CP_F2AR         ; MOVAF: ARG := x
        LEA     TWOPI(PC),A0
        BSR     LD_FAC          ; FAC := 2*PI (FDIVF's load)
        MOVE.B  ARISGN(A5),D0       ; SGNCPR := sign(x) xor sign(2PI)
        MOVE.B  FACSIGN(A5),D1
        EOR.B   D1,D0
        MOVE.B  D0,SGNCPR(A5)
        BSR     FDIV_CORE       ; FAC := x / (2*PI)
        BSR     CP_F2AR         ; MOVAF: ARG := quotient
        BSR     INTFN           ; FAC := INT(quotient)
        BSR     FSUB_CORE       ; FAC := fraction (ARG - FAC)
        LEA     FR4(PC),A0
        BSR     FSUB_MEM        ; FAC := 1/4 - fraction
        MOVE.B  FACSIGN(A5),D0
        MOVE.W  D0,-(SP)        ; PHA: save the sign
        TST.B   FACSIGN(A5)         ; (the MOVE.W above clobbers N
        BPL.S   SIN1_PT         ; with D0's bit 15 -- the 6502's
                                ; PHA leaves the flags alone, so
                                ; the sign must be re-tested here)
                                ; first quadrant
        BSR     FADDH           ; FAC += 1/2
        TST.B   FACSIGN(A5)
        BMI.S   SIN2_PT         ; still negative: quadrant IV
        EORI.B  #$FF,TANSGN(A5)     ; quadrants II/III: flip TANSGN
SIN1_PT BSR     NEGOP_F         ; negate (FAC is >= 0 here)
SIN2_PT LEA     FR4(PC),A0
        BSR     FADD_MEM        ; FAC += 1/4
        MOVE.W  (SP)+,D0        ; PLA: the saved sign
        TST.B   D0
        BPL.S   SIN3_PT
        BSR     NEGOP_F         ; negative quadrant: negate
SIN3_PT LEA     SINCON(PC),A0
        BRA     POLYX
TAN_FN  BSR     MOV1F           ; TEMPF1 := x
        CLR.B   TANSGN(A5)
        BSR     SIN_FN          ; FAC := SIN(x); TEMPF1 := the
                                ; polynomial input (POLYX did it)
        LEA     TEMPF3(A5),A0
        BSR     ST_SLOT_FP      ; TEMPF3 := SIN(x)
        CLR.B   FACOV(A5)
        LEA     TEMPF1(A5),A0
        BSR     LD_SLOT         ; FAC := the reduced argument
        CLR.B   FACSIGN(A5)         ; start off positive
        MOVEQ   #0,D0
        MOVE.B  TANSGN(A5),D0
        BSR.S   COSC_PT         ; FAC := COS(x) (mid-SIN entry)
        LEA     TEMPF3(A5),A0
        BRA     FDIV_IMG        ; FAC := SIN / COS
; COSC -- the original's two-instruction bridge: PHA the
; TANSGN byte, then JMP (not JSR) into SIN1, so the saved
; byte rides ON TOP of this call's return address and
; SIN2_PT's pop finds the byte, not the return address.
; (A plain BSR into SIN1_PT inverts that order and the pop
; eats the return address -- the ?NF ERROR that gave it away.)
COSC_PT MOVE.W  D0,-(SP)        ; PHA
        BRA     SIN1_PT         ; JMP SIN1
ATN_FN  MOVEQ   #0,D7
        MOVE.B  FACSIGN(A5),D7
        MOVE.W  D7,-(SP)        ; PHA: save the sign
        TST.B   FACSIGN(A5)         ; (re-test: MOVE.W clobbers N)
        BPL.S   ATN_1
        BSR     NEGOP_F         ; FAC := |x|
ATN_1   MOVEQ   #0,D7
        MOVE.B  FAC+4(A5),D7
        MOVE.W  D7,-(SP)        ; PHA: save the exponent
        CMPI.B  #$81,FAC+4(A5)
        BCS.S   ATN_2           ; |x| < 1: no reciprocal
        LEA     FONE(PC),A0
        BSR     FDIV_MEM        ; FAC := 1 / x
ATN_2   LEA     ATNCON(PC),A0
        BSR     POLYX           ; FAC := ATN(reduced)
        MOVE.W  (SP)+,D7        ; the saved exponent
        CMPI.B  #$81,D7
        BCS.S   ATN_3           ; was < 1: no correction
        LEA     PI2(PC),A0
        BSR     FSUB_MEM        ; FAC := PI/2 - FAC
ATN_3   MOVE.W  (SP)+,D7        ; the saved sign
        TST.B   D7
        BPL.S   ATN_R
        BRA     NEGOP_F         ; negative argument: negate
ATN_R   RTS

;---------------------------------------------------------------------
; RND -- the original's generator (REALIO=3 form).
; Argument > 0: the next value of the sequence,
;   RNDX := byte-reversed-normalized(RNDX * RMULZC + RADDZC).
; Argument < 0: RNDX := the same transform of the argument
; (a deterministic reseed).
; Argument = 0: the original reads its timer/entropy cells
; and normalizes them into RNDX.  This port has no free
; running timer; the corresponding cells read as zero here
; and in the golden harness alike, so the path collapses to
; FAC := 0 and RNDX := 0 -- which is what the code below
; does, in the original's shape (STRNEX on zero bytes).
; The transform: clear the sign, move the exponent into the
; extension byte, set the exponent to $80 (result in [0,1)),
; reverse the four mantissa bytes, normalize, store to RNDX.
; (For REALIO=3 BOTH byte pairs are reversed.)
;---------------------------------------------------------------------
RND_FN  BSR     SIGN_FAC
        BMI.S     RND_1           ; negative: seed from FAC
        BNE.S   RND_NX          ; positive: next in sequence
        BSR     ZERO_FAC        ; zero: the "timer" path (above)
        LEA     RNDX(A5),A0
        BRA     ST_SLOT_FP      ; RNDX := 0 (tail)
RND_NX  LEA     RNDX(A5),A0
        BSR     LD_SLOT         ; FAC := RNDX (image)
        LEA     RMULZC(PC),A0
        BSR     FMULT_MEM       ; FAC *= RMULZC
        LEA     RADDZC(PC),A0
        BSR     FADD_MEM        ; FAC += RADDZC
RND_1   MOVE.B  FAC(A5),D0        ; reverse the mantissa bytes
        MOVE.B  FAC+3(A5),FAC(A5)
        MOVE.B  D0,FAC+3(A5)
        MOVE.B  FAC+1(A5),D0
        MOVE.B  FAC+2(A5),FAC+1(A5)
        MOVE.B  D0,FAC+2(A5)
        CLR.B   FACSIGN(A5)         ; make it positive
        MOVE.B  FAC+4(A5),FACOV(A5)       ; exponent -> extension byte
        MOVE.B  #$80,FAC+4(A5)        ; result in [0,1)
        BSR     NORMALIZE
        LEA     RNDX(A5),A0
        BRA     ST_SLOT_FP      ; RNDX := FAC (rounded; tail)

;---------------------------------------------------------------------
; POS -- the print head column (POSX, this port's TRMPOS).
; The argument is evaluated by the caller and ignored, as in
; the original.
; PEEK -- GETADR the argument, float the byte.
; GETADR itself lives in the family part build.py inserts
; right after this part (64b-getadr-l.asm = logical, for the
; faithful / Phase-1 layouts; 64b-getadr-p.asm = physical,
; for the rd family -- R2.5 Plan B).  It is split out
; because this part is shared by both families and the
; faithful builds' byte pins must not move.
;---------------------------------------------------------------------
POSFN   MOVEQ   #0,D0
        MOVE.B  POSX(A5),D0
        BRA     GIVAYF
PEEKFN  BSR     GETADR
        MOVEQ   #0,D0
        MOVE.B  (A0),D0
        BRA     SFLOAT32        ; R2-M4 (D6): PEEK returns INT
                                ; (0..255; dispatched via FE_UF_T,
                                ; so no choke point clears it)

;---------------------------------------------------------------------
; POKE address,byte -- GETNUM's shape: FRMNUM, GETADR, comma,
; GETBYT (CONINT, via GETBYTE).
; WAIT address,mask1[,mask2] -- poll until
; ((byte XOR mask2) AND mask1) <> 0; mask2 defaults to 0.
; The poll does not check CTRL-C, as in the original.
;---------------------------------------------------------------------
POKEH   BSR     FRMNUM          ; address -> FAC
        BSR     GETADR          ; A0 = physical address
        MOVE.L  A0,-(SP)        ; (FRMNUM below clobbers A0)
        MOVE.B  #$2C,D0         ; ','
        BSR     SYNCHR
        BSR     FRMNUM          ; value -> FAC
        BSR     GETBYTE         ; D2.B = the byte (CONINT)
        MOVEA.L (SP)+,A0
        MOVE.B  D2,(A0)
        RTS
WAITH   BSR     FRMNUM
        BSR     GETADR
        MOVE.L  A0,POKER(A5)
        MOVE.B  #$2C,D0
        BSR     SYNCHR
        BSR     FRMNUM
        BSR     GETBYTE         ; D2.B = mask1; D0 = current char
        MOVE.B  D2,ANDMSK(A5)
        CLR.B   EORMSK(A5)          ; mask2 defaults to 0
        CMPI.B  #$2C,D0         ; ',' -> a mask2 follows
        BNE.S     WAIT_P
        MOVE.B  #$2C,D0
        BSR     SYNCHR
        BSR     FRMNUM
        BSR     GETBYTE
        MOVE.B  D2,EORMSK(A5)
WAIT_P  MOVEA.L POKER(A5),A0
        MOVE.B  (A0),D0
        MOVE.B  EORMSK(A5),D1       ; (EOR takes a register source
        EOR.B   D1,D0           ; only -- a memory source is
                                ; silently mis-assembled)
        AND.B   ANDMSK(A5),D0
        BEQ     WAIT_P
        RTS

;---------------------------------------------------------------------
; LEN / ASC / VAL / STR$ -- the remaining string functions.
; LEN1's shared setup (FRESTR) is CHKSTR + FREFAC here:
; D2.W = length, A1 = data pointer, the temp (if any) freed.
;---------------------------------------------------------------------
LENFN   BSR     CHKSTR
        BSR     FREFAC
        MOVEQ   #0,D0
        MOVE.W  D2,D0
        BRA     SFLOAT32        ; FAC := length, INT (R2.12: the
                                ; word length reaches 65535,
                                ; past GIVAYF's signed word;
                                ; the compiled LEN was INT
                                ; already)
ASCFN   BSR     CHKSTR
        BSR     FREFAC
        TST.W   D2
        BEQ     IQERR           ; ASC("") is FCERR in the original
        MOVEQ   #0,D0
        MOVE.B  (A1),D0         ; the first character
        BRA     GIVAYF
; VALFN -- R2-M4 (D10): the result takes FIN's D1 type, because
; VAL is dispatched through FE_UF_T (no blanket VALTYP clear):
; INPFIN/FIN below set VALTYP on every path (FIN_PARSE's
; parallel int32 accumulation, FIN_HIT's restore, ZERO_FAC for
; the empty string), so VAL("123") is INT and VAL("1.5") FP.
VALFN   BSR     CHKSTR
        BSR     FREFAC          ; D2.W = length, A1 = data
                                ; (INPFIN/ZERO_FAC set VALTYP)
        TST.W   D2
        BNE.S   VAL_1
        BRA     ZERO_FAC        ; VAL("") = 0 (tail)
VAL_1   MOVE.L  A6,-(SP)        ; save TXTPTR
        MOVEA.L A1,A0           ; plant a terminator at data+len:
        MOVEQ   #0,D0           ; the original overwrites the byte
        MOVE.W  D2,D0           ; past the string, parses, and
        ADDA.L  D0,A0           ; puts it back -- FIN would
        MOVE.L  A0,-(SP)        ; otherwise read whatever follows
        MOVEQ   #0,D0
        MOVE.B  (A0),D0
        MOVE.L  D0,-(SP)
        CLR.B   (A0)
        MOVEA.L A1,A6
        SUBQ.L  #1,A6
        BSR     CHRGET          ; D0 = first character
        BSR     INPFIN          ; parse (INPFIN: FIN + the
                                ; original's leading-sign handling)
        MOVE.L  (SP)+,D0        ; restore the planted byte
        MOVEA.L (SP)+,A0
        MOVE.B  D0,(A0)
        MOVEA.L (SP)+,A6        ; restore TXTPTR
        RTS
STRFN   BSR     CHKNUM
        BSR     FOUT            ; FBUFF := sign char + digits + NUL
        LEA     FBUFF(A5),A0        ; the string is the whole buffer,
        MOVEQ   #0,D2           ; sign included, exactly as the
STRF_L  TST.B   (A0)+           ; original's FOUTC layout gives
        BEQ.S   STRF_D          ; TIMSTR a string from LOFBUF
        ADDQ.W  #1,D2
        BRA     STRF_L
STRF_D  MOVE.B  D2,DSCBUF+4(A5)     ; stage {length, FBUFF}
        CLR.B   DSCBUF+5(A5)
        PEA     FBUFF(A5)
        MOVE.L  (SP)+,DSCBUF(A5)
        MOVE.W  D2,D0           ; copy it into string space
        MOVE.W  D2,-(SP)        ; (FBUFF is below TXTTAB, like
        BSR     STRINI          ; the original's page-0 rule)
        MOVE.W  (SP)+,D2
        LEA     FBUFF(A5),A0
        MOVEA.L FRESPC(A5),A1
        BSR     MOVSTR
        BRA     PUTNEW

;---------------------------------------------------------------------
; LEFT$ / RIGHT$ / MID$ -- the (string, word[, word])
; functions (R2.12: counts are words, 0..65535 via GETWORD,
; ?IQ outside; MID$'s default length is 65535).
; They parse their own argument list (the FE_UF single-argument
; machinery cannot): string first (its descriptor address is
; parked on the stack, as the original's FINGO2 parks it),
; then the word argument(s) via FRMNUM + GETWORD.
; The result is always a fresh copy in string space (STRSPA
; in the original): SUBSTR allocates first and frees the
; source temp second, in the original's order.
; Entry to SUBSTR: STRNG1 = source descriptor address,
; D6.W = offset, D7.W = count (already clamped).
;---------------------------------------------------------------------
FE_LEFT BSR     CHRGET          ; step past the token
        BSR     CHKOPN
        BSR     FRMEVL          ; the string argument
        BSR     CHKSTR
        MOVE.L  FACDSC(A5),-(SP)    ; park the descriptor address
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMNUM
        BSR     GETWORD         ; D2.W = count (0..65535)
        MOVEQ   #0,D7
        MOVE.W  D2,D7
        MOVE.W  D7,-(SP)        ; park it (CHKCLS clobbers D2)
        BSR     CHKCLS
        MOVE.W  (SP)+,D7
        MOVE.L  (SP)+,STRNG1(A5)
        BSR     SUBSTR_PREP     ; D7 := min(count, length)
        MOVEQ   #0,D6           ; offset 0
        BRA     SUBSTR
FE_RIGHT BSR    CHRGET
        BSR     CHKOPN
        BSR     FRMEVL
        BSR     CHKSTR
        MOVE.L  FACDSC(A5),-(SP)
        MOVE.B  #$2C,D0
        BSR     SYNCHR
        BSR     FRMNUM
        BSR     GETWORD         ; D2.W = count (0..65535)
        MOVEQ   #0,D7
        MOVE.W  D2,D7
        MOVE.W  D7,-(SP)
        BSR     CHKCLS
        MOVE.W  (SP)+,D7
        MOVE.L  (SP)+,STRNG1(A5)
        BSR     SUBSTR_PREP     ; D7 := min(count, length),
                                ; D3.W := length
        MOVE.W  D3,D6
        SUB.W   D7,D6           ; offset := length - count
        BRA     SUBSTR
FE_MID  BSR     CHRGET
        BSR     CHKOPN
        BSR     FRMEVL
        BSR     CHKSTR
        MOVE.L  FACDSC(A5),-(SP)    ; park the descriptor address
        MOVE.B  #$2C,D0
        BSR     SYNCHR          ; ','
        BSR     FRMNUM
        BSR     GETWORD         ; D2.W = start position (1-based)
        MOVEQ   #0,D3
        MOVE.W  D2,D3
        MOVE.W  D3,-(SP)        ; park the start
        MOVE.W  #-1,D5          ; default length: 65535 (R2.12)
        CMPI.B  #$2C,D0         ; ',' -> a length follows (D0 is
        BNE.S     MID_1           ; GETWORD's CHRGOT character)
        MOVE.B  #$2C,D0
        BSR     SYNCHR
        BSR     FRMNUM
        BSR     GETWORD         ; D2.W = the length
        MOVE.W  D2,D5
MID_1   MOVE.W  D5,-(SP)        ; park the length (CHKCLS
        BSR     CHKCLS          ; clobbers D2, not D5 -- but keep
        MOVE.W  (SP)+,D5        ; the stack discipline uniform)
        MOVE.W  (SP)+,D3        ; D3.W = start
        MOVE.L  (SP)+,STRNG1(A5)
        TST.W   D3
        BEQ     IQERR           ; position 0 is FCERR
        SUBQ.W  #1,D3           ; offset := start - 1
        MOVE.W  D3,D6
        MOVEA.L STRNG1(A5),A0
        MOVEQ   #0,D4
        MOVE.W  4(A0),D4        ; D4.W = source length word
        ROR.W   #8,D4           ; (+4 low, +5 high)
        CMP.W   D4,D6
        BCC.S     MID_NULL        ; offset >= length: null string
        MOVE.W  D4,D7
        SUB.W   D6,D7           ; available := length - offset
        MOVE.W  D5,D0           ; wanted := the length argument
        CMP.W   D0,D7
        BLS.S     SUBSTR          ; count := min(available, wanted)
        MOVE.W  D0,D7
        BRA.S     SUBSTR
MID_NULL MOVEQ  #0,D7           ; count 0 (offset moot)
        BRA.S     SUBSTR
; SUBSTR_PREP -- clamp D7.W to the source length.
; In: STRNG1 = descriptor address, D7.W = wanted count.
; Out: D7.W = min(wanted, length), D3.W = length.
SUBSTR_PREP MOVEA.L STRNG1(A5),A0
        MOVEQ   #0,D3
        MOVE.W  4(A0),D3        ; source length word
        ROR.W   #8,D3           ; (+4 low, +5 high)
        CMP.W   D3,D7
        BLS.S     SPP_R
        MOVE.W  D3,D7
SPP_R   RTS
; SUBSTR -- build the result string: STRINI allocates the
; result (DSCPNT remembers the source descriptor), FRETMP
; frees the source temp and yields its data, MOVSTR copies
; the slice, PUTNEW pushes the result descriptor.
SUBSTR  MOVE.W  D7,-(SP)        ; park offset/count across
        MOVE.W  D6,-(SP)        ; STRINI (GETSPA/GARBAG inside)
        MOVE.L  STRNG1(A5),FACDSC(A5)   ; STRINI's DSCPNT := the source
        MOVE.W  D7,D0
        BSR     STRINI          ; DSCBUF := {count, string space}
        MOVE.W  (SP)+,D6
        MOVE.W  (SP)+,D7
        MOVEA.L DSCPNT(A5),A0
        BSR     FRETMP          ; source: D2.W len, A1 = data
        MOVEA.L A1,A0
        ADDA.W  D6,A0           ; + offset
        MOVEA.L FRESPC(A5),A1       ; the result block
        MOVE.W  D7,D2           ; count
        BSR     MOVSTR
        BRA     PUTNEW

;---------------------------------------------------------------------
; M5d constants.  Packed 5-byte FP values (exponent, then the
; four mantissa bytes with the sign in the first byte's top
; bit), converted from the original's RADIX 8 listing.
;---------------------------------------------------------------------
FONE    DC.B    $81,$00,$00,$00,$00     ; 1.0
SQRHLF  DC.B    $80,$35,$04,$F3,$34     ; SQR(0.5)
SQRTWO  DC.B    $81,$35,$04,$F3,$34     ; SQR(2)
NEGHLF  DC.B    $80,$80,$00,$00,$00     ; -1/2
LOG2C   DC.B    $80,$31,$72,$17,$F8     ; LN(2)
LOGEB2  DC.B    $81,$38,$AA,$3B,$29     ; LOG2(e)
PI2     DC.B    $81,$49,$0F,$DA,$A2     ; PI/2
TWOPI   DC.B    $83,$49,$0F,$DA,$A2     ; 2*PI
FR4     DC.B    $7F,$00,$00,$00,$00     ; 1/4
; RND's constants are four bytes in the original, laid out
; back to back: a 5-byte unpack reads the FIRST byte of the
; following item as the last mantissa byte.  Both are stored
; here in their effective 5-byte form (RMULZC's 5th byte is
; RADDZC's first; RADDZC's 5th is the $20 that follows it in
; the ROM -- the JSR opcode of RND's first instruction).
RMULZC  DC.B    $98,$35,$44,$7A,$68     ; RND multiplier
RADDZC  DC.B    $68,$28,$B1,$46,$20     ; RND increment
LOGCN2  DC.B    3                       ; LOG polynomial (degree-1)
        DC.B    $7F,$5E,$56,$CB,$79     ; .43425594188
        DC.B    $80,$13,$9B,$0B,$64     ; .57658454134
        DC.B    $80,$76,$38,$93,$16     ; .96180075921
        DC.B    $82,$38,$AA,$3B,$20     ; 2.8853900728
EXPCON  DC.B    7                       ; EXP polynomial (degree-1)
        DC.B    $71,$34,$58,$3E,$56     ; .000021498763697
        DC.B    $74,$16,$7E,$B3,$1B     ; .00014352314036
        DC.B    $77,$2F,$EE,$E3,$85     ; .0013422634824
        DC.B    $7A,$1D,$84,$1C,$2A     ; .0096140170119
        DC.B    $7C,$63,$59,$58,$0A     ; .055505126860
        DC.B    $7E,$75,$FD,$E7,$C6     ; .24022638462
        DC.B    $80,$31,$72,$18,$10     ; .69314718608
        DC.B    $81,$00,$00,$00,$00     ; 1.0
SINCON  DC.B    5                       ; SIN polynomial (degree-1);
                                        ; the original lists two
                                        ; further constants after
                                        ; these that POLYX never
                                        ; reads (degree is 5)
        DC.B    $84,$E6,$1A,$2D,$1B     ; -14.381383816
        DC.B    $86,$28,$07,$FB,$F8     ; 42.07777095
        DC.B    $87,$99,$68,$89,$01     ; -76.704133676
        DC.B    $87,$23,$35,$DF,$E1     ; 81.605223690 (the source's
                                        ; "065" is RADIX 8 = $35 --
                                        ; cross-checked against the
                                        ; cbmbasic2 ROM at $E063, as
                                        ; were all M5d tables)
        DC.B    $86,$A5,$5D,$E7,$28     ; -41.34170209
        DC.B    $83,$49,$0F,$DA,$A2     ; 6.2831853070
ATNCON  DC.B    11                      ; ATN polynomial (degree-1;
                                        ; the source's "13" is
                                        ; RADIX 8 for 11)
        DC.B    $76,$B3,$83,$BD,$D3     ; -.0006847939119
        DC.B    $79,$1E,$F4,$A6,$F5     ; .004850942156
        DC.B    $7B,$83,$FC,$B0,$10     ; -.01611170184
        DC.B    $7C,$0C,$1F,$67,$CA     ; .03420963805
        DC.B    $7C,$DE,$53,$CB,$C1     ; -.05427913276
        DC.B    $7D,$14,$64,$70,$4C     ; .07245719654
        DC.B    $7D,$B7,$EA,$51,$7A     ; -.08980239538
        DC.B    $7D,$63,$30,$88,$7E     ; .1109324134
        DC.B    $7E,$92,$44,$99,$3A     ; -.1428398077
        DC.B    $7E,$4C,$CC,$91,$C7     ; .1999991205
        DC.B    $7F,$AA,$AA,$AA,$13     ; -.3333333157
        DC.B    $81,$00,$00,$00,$00     ; 1.0

;---------------------------------------------------------------------
; Evaluator tables (MATHTBL) and FP constants.  Precedences and
; the constant byte patterns are the original's.
;---------------------------------------------------------------------
; R2-M3: indices 10 (\) and 11 (MOD) join the table, and the
; precedence bytes follow the BASIC-80 order ^ > unary- > * /
; > \ > MOD > + - > relational > NOT > AND > OR: \ is $7A,
; MOD is $79, and + - shift from $79 to $78 so MOD still binds
; tighter than addition.  Every pre-M3 relative order is kept.
MATPREC DC.B    $78,$78,$7B,$7B,$7F,$50,$46,$7D,$5A,$64
        DC.B    $7A,$79         ; \ , MOD
        DC.B    0               ; M5e: alignment pad -- MATPERF and
                                ; DECTBL (both DC.L tables, read with
                                ; longword accesses) must start at an
                                ; even address; without this byte
                                ; they sat at $3935/$395D (odd)
MATPERF DC.L    IADD,ISUB,IMULT,FDIV_CORE
        DC.L    FPWR,IAND,IOR,INEGOP
        DC.L    INOT,RELOPS
        DC.L    IDIVW,IMODW     ; R2-M3: \ and MOD (D2)
DECTBL  DC.L    $FA0A1F00,$00989680,$FFF0BDC0,$000186A0
        DC.L    $FFFFD8F0,$000003E8,$FFFFFF9C,$0000000A
        DC.L    $FFFFFFFF
CON_ONE DC.B    $81,$00,$00,$00,$00
CON_HALF DC.B   $80,$00,$00,$00,$00
CONTEN  DC.B    $84,$20,$00,$00,$00
CON_BILLION DC.B $9E,$6E,$6B,$28,$00
CON_999999999 DC.B $9E,$6E,$6B,$27,$FE
CON_99999999_9 DC.B $9B,$3E,$BC,$1F,$FD
NEG32768 DC.B   $90,$80,$00,$00,$00
        DC.B    0               ; M5e: alignment pad -- C_ZERO is
                                ; word-read as an integer variable's
                                ; value, so it must stay even (the
                                ; MATPERF pad above shifted it odd)
C_ZERO  DC.B    0,0,0,0,0,0,0,0 ; 8-byte FP-zero slot image (R2.11)

;---------------------------------------------------------------------
; Constant strings (kept at the end so code stays contiguous).
;---------------------------------------------------------------------
