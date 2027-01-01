; CRUNCH (EXT flavour) -- the line tokeniser: keyword
; matching, with &H literals copied raw (CRNNORM/CRNAMP).
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
CRNNORM CMPI.B  #$26,D0         ; '&' (EXT1): maybe an &H literal
        BEQ   CRNAMP            ; (in the EXT1 part): copy it raw so
                                ; &HDEF / &HEND are not tokenized
        CMPI.B  #$22,D0         ; '"' opens a string
        BEQ   CRNQ
