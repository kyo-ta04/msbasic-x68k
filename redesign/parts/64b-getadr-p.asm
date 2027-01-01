; GETADR -- PHYSICAL family part (rd family, R2.5 Plan B).
; Inserted by build.py right after 64-core-b3.asm for the
; rd-c / rvm variants.  Do not assemble on its own.
;
; GETADR -- the original's address conversion, widened by R1
; and made PHYSICAL by R2.5: a negative value or a value at
; or above the config ceiling is ?IQ ERROR; the full 32-bit
; integer IS the physical address -- no ZPBASE offset is
; added anywhere.  PEEK(0) reads the reset vectors, the
; interpreter's own pointers sit in the $400 zero page, and
; the ACIA answers at its true $80E000.  The ceiling is the
; ADDRXP config equate (r28-64k Step 6): $A1 (exponent 161,
; >= 2^32) in the rd config, $91 (exponent 145, >= 65536)
; in the r28-64k config, so a 64K address never silently
; wraps on the 16-bit bus.
;---------------------------------------------------------------------
        EVEN                    ; code entry: even by construction
GETADR  BSR     FAC2FP          ; R2.10: convert the shadow form
        TST.B   FACSIGN(A5)
        BMI     IQERR           ; negative address: FCERR
        CMPI.B  #ADDRXP,FAC+4(A5)     ; exponent ceiling: ?IQ above
        BCC     IQERR
        BSR     QINT            ; integer into FAC+1..FAC+4
        MOVE.B  FAC(A5),D0        ; the full 32-bit value,
        LSL.L   #8,D0           ; byte-assembled (odd-safe)
        MOVE.B  FAC+1(A5),D0
        LSL.L   #8,D0
        MOVE.B  FAC+2(A5),D0
        LSL.L   #8,D0
        MOVE.B  FAC+3(A5),D0
        MOVEA.L D0,A0           ; the value IS the address
        RTS
