;=====================================================================
; VM file family (2026-12-06): opcodes 62-65 and CALLFN
; 29/30, the compiled dialect's OPEN / CLOSE / PRINT# /
; LINE INPUT# / EOF / MKI$ -- the subset the rewritten
; flagships use.  All channel semantics live in the shared
; core (70-ext1-filecore.asm, assembled just before this
; part in the rvm flavour, above the kernel-home window);
; these handlers only adapt the VM stack / operands to the
; core's entry contracts.  PRINT# is the string form only
; (Kyo, 2026-12-06); SYSTEM compiles to END, so there is
; no SYSTEM opcode and [V] SYSTEM stays ?SN.
;
; Operand encodings (BCOMP.BAS and bcomp.py agree):
;   62 OPEN        stack: filespec string; imm: mode
;                  (1 INPUT, 2 OUTPUT, 3 APPEND), channel
;   63 CLOSE       imm: channel (0 = all)
;   64 PRINT#      stack: string; imm: channel, newline
;                  flag (1 = append CRLF, the no-';' form)
;   65 LINE INPUT# imm: channel, string-variable slot
;   CALLFN 29 EOF  stack: channel INT -> INT (-1 / 0)
;   CALLFN 30 MKI$ stack: INT -> 4-byte big-endian string
;
; Console INPUT family (2026-12-07, so SLOTCOPY-class
; utilities compile): opcode 67 INPUT and CALLFN 31
; INPUT$.  INPUT mirrors the interpreter's INPUTH/INLOOP
; semantics over the shared INPFIN/INPSTR item parsers:
; optional prompt literal, "? " via QINLIN, an empty first
; line stops silently (the VM has no CONT, so the stop is
; RVM_END), missing items read on with "?? ", a bad item
; terminator prints ?REDO FROM START and restarts the
; statement, leftover data prints ?EXTRA IGNORED.  CTRL-C
; during the line read takes INLIN's INLBRK -> BRKGO path,
; the same break the VM's BRKCHK raises.
;   67 INPUT       imm: prompt length, prompt bytes,
;                  var count, then per var: type
;                  (0 FP, 1 INT, 2 STR), slot
;   CALLFN 31 INPUT$ stack: count INT, channel INT ->
;                  string of up to count bytes (EOF
;                  shortens; count outside 0-65535 is
;                  ?FC, the interpreter's GETWORD rule
;                  at R2.12; bytes land directly in the
;                  arena block, no FBUF staging)
;=====================================================================
        EVEN

RVM_OPEN MOVE.B (A3)+,D0        ; mode immediate
        MOVE.B  D0,FOPMODE
        MOVEQ   #0,D2
        MOVE.B  (A3)+,D2        ; channel immediate (parked
        MOVE.W  D2,-(SP)        ; across FSP_CORE)
        SUBA.W  #16,A4          ; pop the filespec string
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A1         ; data
        BSR     FSP_CORE        ; FSSLT / FSHAS / FSNAME
        MOVE.B  FSSLT,FOPSLOT
        MOVE.W  (SP)+,D2
        BSR     FCHRNG          ; D7 = channel 1-3
        BSR     OP_GO           ; the shared state machine
        BRA     RVM_NEXT

RVM_CLOSE MOVE.B (A3)+,D2       ; channel immediate
        TST.B   D2
        BNE.S   RVM_CL_1
        BSR     FCINIT          ; bare CLOSE: every channel
        BRA     RVM_NEXT
RVM_CL_1 BSR    FCHRNG
        BSR     FENTR
        CLR.B   (A2)            ; mark closed (not an error
        BRA     RVM_NEXT        ; when it was not open)

RVM_PRINTF2 MOVE.B (A3)+,D2     ; PRINT# (string form)
        MOVE.B  (A3)+,D3        ; newline flag
        BSR     FCHRNG
        MOVEQ   #2,D4
        BSR     FSEL            ; output channel, slot selected
        SUBA.W  #16,A4          ; pop the string
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; length word
        ROR.W   #8,D1
        MOVEA.L (A0),A0         ; data
        MOVE.B  #1,OUTTAPE(A5)      ; MONCOUT now writes to tape
        TST.W   D1
        BEQ.S   RVM_PF_NL
RVM_PF_L MOVE.B (A0)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D1
        BNE     RVM_PF_L
RVM_PF_NL TST.B D3
        BEQ.S   RVM_PF_D
        BSR     CRDO            ; CRLF, redirected to tape
RVM_PF_D CLR.B  OUTTAPE(A5)
        BRA     RVM_NEXT

RVM_LINEIN MOVE.B (A3)+,D2      ; LINE INPUT# channel
        MOVE.W  D2,-(SP)        ; park it across RVM_SLOT
        BSR     RVM_SLOT        ; A0 = target descriptor
        MOVE.L  A0,-(SP)
        MOVE.W  4(SP),D2        ; the channel again
        BSR     FCHRNG
        MOVEQ   #1,D4
        BSR     FSEL            ; input channel, slot selected
        LEA     FBUF,A1
        BSR     TGLINE          ; D2.W = length, D3.B = EOF
        TST.B   D3
        BNE     FCERR           ; past end: ?FC, as [R]
        MOVE.W  D2,-(SP)        ; park the length across ALLOC
        MOVE.W  D2,D0
        MOVEA.L 2(SP),A1        ; owner = target descriptor
        BSR     RVM_ALLOC       ; A0 = fresh arena data
        MOVE.W  (SP)+,D2
        MOVEA.L (SP)+,A1        ; target descriptor
        ADDQ.L  #2,SP           ; drop the parked channel
        MOVE.L  A0,(A1)
        MOVE.W  D2,D0           ; length word at +4/+5
        ROR.W   #8,D0
        MOVE.W  D0,4(A1)
        MOVE.W  #$00FF,6(A1)    ; pad 0, slot type $FF
        MOVE.B  #2,15(A1)       ; string tag
        LEA     FBUF,A2
        TST.W   D2
        BEQ     RVM_NEXT
RVM_LI_L MOVE.B (A2)+,(A0)+
        SUBQ.W  #1,D2
        BNE     RVM_LI_L
        BRA     RVM_NEXT

RVM_FN_EOF SUBA.W #16,A4        ; CALLFN 29: EOF(channel)
        MOVE.L  8(A4),D2
        CMPI.L  #1,D2
        BCS     FCERR
        CMPI.L  #3,D2
        BHI     FCERR
        MOVE.L  D2,D7
        MOVEQ   #1,D4
        BSR     FSEL            ; input channel, slot selected
        MOVEQ   #0,D0           ; data ready: not EOF
        BSR     TG_PEND         ; a peeked byte pending on this
        BEQ.S   RVM_EOF_R       ; slot is data, tape or not
        MOVE.B  TAPESTA,D1
        ANDI.B  #$01,D1
        BNE.S   RVM_EOF_R
        MOVEQ   #-1,D0          ; EOF
RVM_EOF_R MOVE.L D0,8(A4)
        MOVE.B  #1,15(A4)       ; INT tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_FN_INPS SUBA.W #16,A4       ; CALLFN 31: INPUT$(n, #ch)
        MOVE.L  8(A4),D2        ; channel (top entry)
        BSR     FCHRNG          ; D7 = channel 1-3 (?FC else)
        MOVEQ   #1,D4
        BSR     FSEL            ; input channel, slot selected
        MOVE.L  -8(A4),D6       ; count (entry below)
        CMPI.L  #65535,D6
        BHI     FCERR           ; GETWORD's word range
        MOVE.W  D6,-(SP)        ; park across ALLOC (GC clobbers
        MOVE.W  D6,D0           ; D0-D3; D6 survives, but the
        LEA     -8(A4),A1       ; owner is the result inline
        BSR     RVM_ALLOC       ; descriptor; A0 = arena data
        MOVE.W  (SP)+,D6
        MOVE.L  A0,-8(A4)       ; descriptor: data pointer
        MOVEA.L A0,A2           ; write cursor in the block
        MOVEQ   #0,D5           ; bytes read
RVM_IPS_L CMP.W D6,D5
        BCC.S   RVM_IPS_D       ; the count is reached
        BSR     TG_TAKE         ; TGLINE's peeked byte comes first
        BNE.S   RVM_IPS_R
        MOVE.B  D0,(A2)+
        ADDQ.W  #1,D5
        BRA.S   RVM_IPS_L
RVM_IPS_R MOVE.B TAPESTA,D0
        ANDI.B  #$01,D0
        BEQ.S   RVM_IPS_D       ; EOF: return what there is
        MOVEQ   #10,D1          ; pace DATA reads (TGLINE note)
RVM_IPS_P DBRA  D1,RVM_IPS_P
        MOVE.B  TAPEDAT,(A2)+
        ADDQ.W  #1,D5
        BRA.S   RVM_IPS_L
RVM_IPS_D MOVE.W D5,D0           ; actual length word at
        ROR.W   #8,D0           ; descriptor +4 (entry -8+4)
        MOVE.W  D0,-4(A4)
        CLR.B   -2(A4)          ; pad
        LEA     -8(A4),A1
        MOVE.L  A1,-16(A4)      ; descriptor self-pointer
        MOVE.B  #2,-1(A4)       ; string tag
        CMP.W   D6,D5           ; EOF-short?  return the unused
        BEQ     RVM_NEXT        ; tail: the block is the arena
        MOVEQ   #0,D0           ; top, so the bump drops by the
        MOVE.W  D6,D0           ; tail and the header length
        MOVEQ   #0,D1           ; follows the descriptor (GC
        MOVE.W  D5,D1           ; block size reads the header)
        SUB.L   D1,D0
        SUB.L   D0,VMCTL+4      ; arena bump := block end
        MOVEA.L -8(A4),A0
        MOVE.W  D5,-2(A0)       ; header length := actual
        BRA     RVM_NEXT        ; A4 already rests past the
                                ; result (the channel entry
                                ; was dropped by the SUBA)

RVM_INPUT MOVE.L A3,-(SP)       ; operand start (REDO restart)
RVM_IN_REDO MOVEA.L (SP),A3
        MOVEQ   #0,D3
        MOVE.B  (A3)+,D3        ; prompt length
        BEQ.S   RVM_IN_RD
RVM_IN_PL MOVE.B (A3)+,D0
        BSR     OUTDO
        SUBQ.W  #1,D3
        BNE     RVM_IN_PL
RVM_IN_RD BSR   QINLIN          ; "? " and a line into BUF
        TST.B   BUF
        BEQ     RVM_IN_EMPTY    ; empty first line: stop
        MOVE.B  #$2C,BUFM1      ; plant the ',' sentinel
        LEA     BUFM1,A6        ; data-side pointer
        MOVEQ   #0,D4
        MOVE.B  (A3)+,D4        ; variable count
RVM_IN_VL TST.W D4
        BEQ     RVM_IN_END
        MOVE.B  (A6),D0         ; terminator at the pointer?
        BEQ.S   RVM_IN_NEED
        CMPI.B  #$3A,D0
        BNE.S   RVM_IN_ITEM
RVM_IN_NEED MOVE.B #$3F,D0      ; the extra '?' ("?? ")
        BSR     OUTDO
        BSR     QINLIN
        MOVE.B  #$2C,BUFM1
        LEA     BUFM1,A6
RVM_IN_ITEM BSR CHRGET          ; D0 = first item character
        MOVEQ   #0,D5
        MOVE.B  (A3)+,D5        ; variable type (the slot byte
                                ; is read only AFTER the parse:
                                ; RVM_SLOT clobbers D0, which
                                ; INPFIN/INPSTR enter on; and
                                ; the type is parked across the
                                ; parse: FIN counts fraction
                                ; digits in D5)
        MOVE.W  D4,-(SP)        ; park the count
        MOVE.W  D5,-(SP)        ; park the type
        CMPI.B  #2,D5
        BEQ.S   RVM_IN_STR
        BSR     INPFIN          ; numeric item -> FAC
        BSR     RVM_SLOT        ; A0 = slot
        TST.W   (SP)            ; the parked type
        BNE.S   RVM_IN_INT
        BSR     ST_SLOT_FP      ; FP: store FAC image at slot
        CLR.B   15(A0)          ; FP tag
        BRA.S   RVM_IN_TRM
RVM_IN_INT MOVE.L A0,-(SP)
        LEA     8(A0),A0
        MOVE.L  A0,FORPNT(A5)
        BSR     STO_INT32       ; FAC -> int32 at FORPNT (?IQ
                                ; out of range, as [R])
        MOVEA.L (SP)+,A0
        MOVE.B  #1,15(A0)       ; INT tag
        BRA.S   RVM_IN_TRM
RVM_IN_STR BSR  INPSTR          ; string item -> FAC temp
        BSR     RVM_SLOT        ; A0 = slot
        MOVE.L  A0,-(SP)        ; park the slot
        MOVEA.L FACDSC(A5),A1       ; temp descriptor (R2.12)
        MOVEQ   #0,D2
        MOVE.W  4(A1),D2        ; length word
        ROR.W   #8,D2
        MOVE.L  (A1),-(SP)      ; park the data pointer
        MOVE.W  D2,-(SP)        ; park the length
        MOVE.W  D2,D0
        MOVEA.L 6(SP),A1        ; owner = target descriptor
        BSR     RVM_ALLOC       ; A0 = fresh arena data
        MOVE.W  (SP)+,D2
        MOVEA.L (SP)+,A2        ; source data
        MOVEA.L (SP)+,A1        ; target descriptor
        MOVE.L  A0,(A1)
        MOVE.W  D2,D0           ; length word at +4/+5
        ROR.W   #8,D0
        MOVE.W  D0,4(A1)
        MOVE.W  #$00FF,6(A1)    ; pad 0, slot type $FF
        MOVE.B  #2,15(A1)       ; string tag
        TST.W   D2
        BEQ.S   RVM_IN_TRM
RVM_IN_SC MOVE.B (A2)+,(A0)+
        SUBQ.W  #1,D2
        BNE     RVM_IN_SC
RVM_IN_TRM BSR  CHRGOT          ; the item terminator must be
        BEQ.S   RVM_IN_OK       ; NUL, ':' or ','
        CMPI.B  #$2C,D0
        BEQ.S   RVM_IN_OK
        LEA     TRYAGN(PC),A0   ; "?REDO FROM START"
        BSR     STROUT
        BSR     CRDO
        ADDQ.L  #4,SP           ; drop parked type + count
        BRA     RVM_IN_REDO
RVM_IN_OK ADDQ.L #2,SP           ; drop the parked type
        MOVE.W  (SP)+,D4
        SUBQ.W  #1,D4
        BRA     RVM_IN_VL
RVM_IN_END TST.B (A6)           ; leftover data on the line?
        BEQ.S   RVM_IN_FIN
        LEA     EXIGNT(PC),A0   ; "?EXTRA IGNORED"
        BSR     STROUT
        BSR     CRDO
RVM_IN_FIN ADDQ.L #4,SP         ; drop the operand start
        BRA     RVM_NEXT
RVM_IN_EMPTY ADDQ.L #4,SP
        BRA     RVM_END         ; silent stop (the VM has no
                                ; CONT; [R] re-runs via CONT)

RVM_FN_MKI SUBA.W #16,A4        ; CALLFN 30: MKI$(int)
        MOVE.L  8(A4),-(SP)     ; park the pattern across ALLOC
        MOVEQ   #4,D0
        LEA     8(A4),A1        ; owner = inline descriptor
        BSR     RVM_ALLOC       ; A0 = data
        MOVE.L  (SP)+,D3
        MOVE.L  D3,(A0)         ; big-endian long store is
                                ; the MKI$ byte order
        MOVE.L  A0,8(A4)        ; descriptor: data pointer
        MOVE.B  #4,12(A4)       ; descriptor: length word
        CLR.B   13(A4)          ; high byte (byte stores:
        CLR.B   14(A4)          ; pad; a word at +13 is odd)
        LEA     8(A4),A0
        MOVE.L  A0,(A4)         ; descriptor self-pointer
        MOVE.B  #2,15(A4)       ; string tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)
