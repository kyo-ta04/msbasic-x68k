; Interpreter core, part A5 -- EXEC (the original's
; NEWSTT): CTRL-C check, then dispatch via EXCOL.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
EXEC    BSR     BRKCHK          ; M5g: CTRL-C check (NEWSTT head)
        MOVE.B  (A6),D0         ; ...and the terminator is processed
        BNE   EXCOL
        MOVE.W  CURLIN(A5),D0       ; end of line: direct or program?
        CMPI.W  #$FFFF,D0
        BEQ     READY           ; direct line finished
        MOVEA.L CURLINP(A5),A0
        MOVEA.L (A0),A0         ; next line (or the end marker)
        TST.L   (A0)
        BEQ     READY           ; end marker: program finished
        MOVE.L  A0,CURLINP(A5)
        MOVE.W  4(A0),CURLIN(A5)
        LEA     5(A0),A6        ; A6 = text-1 of the new line
        BRA   FETCH
