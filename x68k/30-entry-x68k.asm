; Entry -- Human68k (.X) spike variant.
; Input-mode selection copied from the proven EhBASIC unified
; wrapper (ehbasic-has-spike, 2026-12-14): command line -s / -i
; (PSP at A0 on entry, command-line pointer at PSP+$20, length
; byte then text) forces script / interactive.  Otherwise probe
; stdin with DOS _FILEDATE handle 0, dt=0: console returns 0,
; a regular-file redirect returns a nonzero DOS datetime.
; Script mode preloads stdin to EOF into INBUF.
        .text
START   MOVE.W  #-1,X68OUTFH    ; MONCOUT to console
        MOVEA.L $20(A0),A1      ; command-line buffer
        MOVEQ   #0,D1
        MOVE.B  (A1)+,D1        ; length byte
        MOVE.L  A1,X68CMDPTR    ; keep for RVM.X / future ARG$
        MOVE.L  D1,X68CMDLEN
X68SCAN SUBQ.L  #1,D1
        BMI     X68PROBE
        MOVE.B  (A1)+,D0
        CMPI.B  #$2D,D0         ; '-'
        BNE     X68SCAN
        SUBQ.L  #1,D1
        BMI     X68PROBE
        MOVE.B  (A1)+,D0
        CMPI.B  #$73,D0         ; 's'
        BEQ     X68SETSC
        CMPI.B  #$53,D0         ; 'S'
        BEQ     X68SETSC
        CMPI.B  #$69,D0         ; 'i'
        BEQ     X68SETIN
        CMPI.B  #$49,D0         ; 'I'
        BEQ     X68SETIN
        CMPI.B  #$76,D0         ; 'v'
        BEQ     X68VERB1
        CMPI.B  #$56,D0         ; 'V'
        BNE     X68SCAN
X68VERB1 MOVE.B #1,X68VERB
        BRA     X68SCAN
X68SETSC MOVE.B #1,INMODE      ; -s: script (keep scanning
        BRA     X68SCAN          ; so -v order does not matter)
X68SETIN MOVE.B #2,INMODE      ; -i: interactive marker
        BRA     X68SCAN
X68PROBE CMPI.B #1,INMODE
        BEQ     X68SCRIPT
        CMPI.B  #2,INMODE
        BEQ     X68CLRIN
        CLR.L   -(SP)           ; dt 0 = get file date/time
        CLR.W   -(SP)           ; handle 0 = stdin
        DC.W    $FF57           ; _FILEDATE
        LEA     6(SP),SP
        TST.L   D0
        BLE     X68INTER
X68SCRIPT MOVE.B #1,INMODE      ; script mode: preload stdin
        LEA     INBUF,A2
        MOVE.L  #65536,D2
        MOVEQ   #0,D3
X68RD   MOVE.L  D2,-(SP)
        MOVE.L  A2,-(SP)
        CLR.W   -(SP)           ; handle 0 = stdin
        DC.W    $FF3F           ; _READ
        LEA     10(SP),SP
        TST.L   D0
        BLE     X68DONE
        ADDA.L  D0,A2
        ADD.L   D0,D3
        SUB.L   D0,D2
        BNE     X68RD
X68DONE MOVE.L  D3,INLEN
        CLR.L   INPOS
X68CLRIN CLR.B  INMODE
X68INTER BRA    INIT
