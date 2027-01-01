; USR -- PHYSICAL family part (rd family, R2.5 Plan B).
; Appended by build.py after 70-ext1.asm for the rd-c / rvm
; variants.  Do not assemble on its own.
;
; USRVEC -- the USR dispatch vector: a LONG at $734
; (physical), holding the PHYSICAL address of the user
; routine.  The slot sits just past ZPSIZE, so INIT's clear
; loop never touches it; the EXT INIT part clears it
; explicitly at cold start (CLR.L -- on the logical family
; the same instruction also clears the two unallocated
; padding bytes after the word slot), and NEW leaves it
; alone (a set vector survives, like the original's RAM
; USRLOC).  0 = unset.  Host setup (from BASIC): LOKE
; 1844,<address> (1844 = $734) -- e.g. LOKE 1844,&H7000 for
; a routine at $7000.  The routine is called with A0
; pointing at FAC (the argument; the result is whatever it
; leaves in FAC and FACSIGN) and must return with RTS.
; R3 FAC layout at A0: +0..+3 mantissa long (hidden bit),
; +4 exponent, +5 FACOV, +6 sign.  No shim: routines written
; for the pre-R3 layout (exponent at +0) are not compatible.
; R2.5 widened the slot from a word holding a logical
; address (the 6502 original's shape, where a word WAS a
; full pointer) to a long holding a physical address, so
; USR routines may live anywhere in the 32-bit space,
; user RAM included.
;=====================================================================
USRVEC  EQU     $334     ; EXT1: USR vector (long, physical)

;---------------------------------------------------------------------
; USRFN -- the USR function (the original's USR, m6502.asm:
; the argument is in FAC, the call goes through a RAM vector,
; the result is what the routine leaves in FAC).  An unset
; vector (0) is ?FC ERROR -- the original initializes its
; vector to the FCERR routine itself, so an unconfigured USR
; has always reported FC.  A string argument is ?TM ERROR
; (FE_UFN_T's CHKNUM already ran).  The routine is called with
; A0 pointing at FAC and must RTS back.
; R2-M4 (D8) -- the type tag, added WITHOUT breaking the
; A0 = FAC convention above: before the call, USRFN mirrors
; the argument's type into USRTYP (physical $5F2, readable
; by the routine -- and PEEKable from BASIC): 1 = INT, with
; FACINT holding the argument, 0 = FP.  The FP shadow at A0
; is materialised either way, so a legacy routine reading
; FAC sees the exact argument.  FACTYP (physical $5F0) is
; then CLEARED: it is the result-type flag, starting at FP
; (R2.10: the cell is USR ABI only; internally the type code
; lives in VALTYP, and USRFN translates at this boundary).
; A routine declares an INT result by setting FACTYP = 1
; and FACINT = the value before its RTS; USRFN then takes
; FACINT as authoritative (a lazy INT; the shadow rebuilds
; at the first FP consumer).  A legacy routine that never
; touches FACTYP returns with it still 0, and its FAC is
; the FP result, exactly as before R2.
;---------------------------------------------------------------------
        EVEN                    ; code entry: even by construction
USRFN   MOVE.L  USRVEC(A5),D0       ; R2.5: vector (long, physical)
        BEQ     FCERR           ; unset: ?FC ERROR
        MOVE.L  D0,-(SP)        ; entry point rides out the
        BSR     FAC2I           ; R2.10: derive FACINT if code 2
        BSR     FAC2FP          ; (a stale tag argues as FP); the
        MOVEA.L (SP)+,A1        ; shadow at A0 is exact either way
        MOVE.B  VALTYP(A5),D0       ; mirror the argument's type:
        BEQ.S     USR_CL          ; 1 = INT (FACINT valid), 0 = FP
        MOVEQ   #1,D0
USR_CL  MOVE.B  D0,USRTYP(A5)
        CLR.B   FACTYP(A5)          ; result-type flag starts at FP
        LEA     FAC(A5),A0          ; A0 -> FAC (argument / result)
        MOVE.L  A5,-(SP)        ; user routine may
        JSR     (A1)            ; clobber A5: save it
        MOVE.L  (SP)+,A5
        TST.B   FACTYP(A5)          ; did the routine declare INT?
        BEQ.S     USR_R           ; no: FAC is the FP result
        MOVE.L  FACINT(A5),D0       ; yes: FACINT is authoritative
        BRA     SFLOAT32        ; (a lazy INT, VALTYP := 1)
USR_R   CLR.B   VALTYP(A5)          ; FP result
        RTS
