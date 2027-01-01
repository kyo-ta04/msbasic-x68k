; INIT (EXT flavour) -- cold start: clear the ZP workspace,
; then clear USRVEC explicitly (it sits past the clear range).
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
INIT    LEA     ZPBASE,A5   ; A5 = ZP base, reserved
        MOVEA.L A5,A0
        MOVE.W  #ZPSIZE,D0
INICLR  CLR.B   (A0)+
        SUBQ.W  #1,D0
        BNE   INICLR
        CLR.L   $334(A5)     ; EXT1: USR vector := unset (0).
        CLR.B   OUTTAPE(A5)         ; stage 1: the SAVE redirect
                                ; starts off (OUTTAPE sits past
                                ; the clear range, in $FF fill)
                                ; R2.5: the slot is a long on the
                                ; rd family; on the logical family
                                ; it is a word and the two bytes
                                ; after it (+$336/7) are unallocated.
                                ; The slot sits just past ZPSIZE, so
                                ; the loop above never clears it; a
                                ; reused page can hold residue, so
                                ; clear it here.
                                ; NEW does not touch it (the vector
                                ; survives, like the original's RAM
                                ; USRLOC).
