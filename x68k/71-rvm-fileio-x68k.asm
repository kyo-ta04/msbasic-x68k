;=====================================================================
; VM file family, Human68k form (stage 3a): opcodes 62-65
; and CALLFN 29/30/31, opcode 67 INPUT -- the flagship
; 71-rvm-fileio.asm handlers rewired from the tape channel
; core (FSP_CORE/OP_GO/FSEL/TGLINE) to the x68k DOS channel
; implementation (70-ext1-file-x68k.asm: X68OPGO/X68CHSEL/
; X68LINE/X68TAKE/X68GETB).  Semantics identical; the
; filespec string is now a plain Human68k path.
;
; A4 (VM value-stack pointer) and A3 (VM PC, R2.9;
; A5 = ZP base) are parked
; around every channel call: the x68k channel code uses
; A4 as its reader-state-block pointer.
;
; Operand encodings: as flagship (see 71-rvm-fileio.asm).
;=====================================================================
        EVEN

RVM_OPEN MOVE.B (A3)+,D0        ; mode immediate
        MOVE.B  D0,X68OPMODE
        MOVEQ   #0,D2
        MOVE.B  (A3)+,D2        ; channel immediate
        MOVE.W  D2,-(SP)
        SUBA.W  #16,A4          ; pop the filespec string
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A1         ; data
        CMPI.W  #127,D2
        BHI     FCERR           ; path too long
        LEA     X68NAME,A2
        TST.W   D2
        BEQ     RVM_OP_NM
RVM_OP_CP MOVE.B (A1)+,(A2)+
        SUBQ.W  #1,D2
        BNE     RVM_OP_CP
RVM_OP_NM CLR.B (A2)
        MOVE.W  (SP)+,D2
        BSR     FCHRNG          ; D7 = channel 1-3
        MOVEM.L A3-A4,-(SP)
        BSR     X68OPGO         ; DOS open (shared with OPENH)
        MOVEM.L (SP)+,A3-A4
        BRA     RVM_NEXT

RVM_CLOSE MOVE.B (A3)+,D2       ; channel immediate
        TST.B   D2
        BNE     RVM_CL_1
        MOVEM.L A3-A4,-(SP)
        BSR     FCINIT          ; bare CLOSE: every channel
        MOVEM.L (SP)+,A3-A4
        BRA     RVM_NEXT
RVM_CL_1 BSR    FCHRNG
        MOVEM.L A3-A4,-(SP)
        BSR     X68CHBLK        ; A2 mode, A4 state block
        TST.B   (A2)
        BEQ     RVM_CL_2        ; not open: not an error
        CLR.B   (A2)
        BSR     X68CLOSEA4
RVM_CL_2 MOVEM.L (SP)+,A3-A4
        BRA     RVM_NEXT

RVM_PRINTF2 MOVE.B (A3)+,D2     ; PRINT# (string form)
        MOVE.B  (A3)+,D3        ; newline flag
        BSR     FCHRNG
        SUBA.W  #16,A4          ; pop the string
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; length word
        ROR.W   #8,D1
        MOVEA.L (A0),A0         ; data
        MOVEM.L A3-A4,-(SP)
        MOVE.W  D3,-(SP)        ; park newline flag + string
        MOVE.W  D1,-(SP)
        MOVE.L  A0,-(SP)
        MOVEQ   #2,D4
        BSR     X68CHSEL        ; output channel
        BSR     X68OUTON        ; MONCOUT -> channel handle
        MOVEA.L (SP)+,A0
        MOVE.W  (SP)+,D1
        TST.W   D1
        BEQ     RVM_PF_NL
RVM_PF_L MOVE.B (A0)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D1
        BNE     RVM_PF_L
RVM_PF_NL MOVE.W (SP)+,D3
        TST.B   D3
        BEQ     RVM_PF_D
        BSR     CRDO
RVM_PF_D BSR    X68OUTOFF       ; flush; ?FC on write error
        MOVEM.L (SP)+,A3-A4
        BRA     RVM_NEXT

RVM_LINEIN MOVE.B (A3)+,D2      ; LINE INPUT# channel
        MOVE.W  D2,-(SP)        ; park it across RVM_SLOT
        BSR     RVM_SLOT        ; A0 = target descriptor
        MOVE.L  A0,-(SP)
        MOVE.W  4(SP),D2        ; the channel again
        BSR     FCHRNG
        MOVEM.L A3-A4,-(SP)
        MOVEQ   #1,D4
        BSR     X68CHSEL        ; input channel
        LEA     FBUF,A1
        BSR     X68LINE         ; D2.W = length, D3.B = EOF
        MOVEM.L (SP)+,A3-A4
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
        MOVEM.L A3-A4,-(SP)
        MOVEQ   #1,D4
        BSR     X68CHSEL        ; input channel; A4 = block
        MOVEQ   #0,D0           ; data ready: not EOF
        TST.B   7(A4)           ; stash pending?
        BNE     RVM_EOF_R
        MOVE.W  2(A4),D1
        CMP.W   4(A4),D1
        BCS     RVM_EOF_R       ; buffered bytes remain
        BSR     X68GETB         ; refill; byte goes to stash
        BEQ     RVM_EOF_1       ; Z=1: truly EOF
        MOVE.B  D0,6(A4)
        MOVE.B  #1,7(A4)
        MOVEQ   #0,D0
        BRA     RVM_EOF_R
RVM_EOF_1 MOVEQ #-1,D0
RVM_EOF_R MOVEM.L (SP)+,A3-A4
        MOVE.L  D0,8(A4)
        MOVE.B  #1,15(A4)       ; INT tag
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_FN_INPS SUBA.W #16,A4       ; CALLFN 31: INPUT$(n, #ch)
        MOVE.L  8(A4),D2        ; channel (top entry)
        BSR     FCHRNG          ; D7 = channel 1-3 (?FC else)
        MOVE.L  -8(A4),D6       ; count (entry below)
        CMPI.L  #65535,D6
        BHI     FCERR           ; GETWORD's word range (R2.12)
        MOVE.W  D6,-(SP)        ; park across ALLOC
        MOVE.W  D6,D0
        LEA     -8(A4),A1       ; owner = result inline desc
        BSR     RVM_ALLOC       ; A0 = arena data (direct, no
        MOVE.W  (SP)+,D6        ; FBUF staging)
        MOVE.L  A0,-8(A4)       ; descriptor: data pointer
        MOVEA.L A0,A2           ; write cursor in the block
        MOVEM.L A3-A4,-(SP)
        MOVE.W  D6,-(SP)
        MOVEQ   #1,D4
        BSR     X68CHSEL        ; input channel; A4 = block
        MOVE.W  (SP)+,D6
        MOVEQ   #0,D5           ; bytes read
RVM_IPS_L CMP.W D6,D5
        BCC     RVM_IPS_D       ; the count is reached
        BSR     X68TAKE         ; stash first (Z=0: byte)
        BEQ     RVM_IPS_S
        BSR     X68GETB
        BEQ     RVM_IPS_D       ; EOF: return what there is
RVM_IPS_S MOVE.B D0,(A2)+
        ADDQ.W  #1,D5
        BRA     RVM_IPS_L
RVM_IPS_D MOVEM.L (SP)+,A3-A4
        MOVE.W  D5,D0           ; actual length word
        ROR.W   #8,D0
        MOVE.W  D0,-4(A4)
        CLR.B   -2(A4)          ; pad
        LEA     -8(A4),A1
        MOVE.L  A1,-16(A4)      ; descriptor self-pointer
        MOVE.B  #2,-1(A4)       ; string tag
        CMP.W   D6,D5           ; EOF-short?  return the tail
        BEQ     RVM_NEXT
        MOVEQ   #0,D0
        MOVE.W  D6,D0
        MOVEQ   #0,D1
        MOVE.W  D5,D1
        SUB.L   D1,D0
        SUB.L   D0,VMCTL+4      ; arena bump := block end
        MOVEA.L -8(A4),A0
        MOVE.W  D5,-2(A0)       ; header length := actual
        BRA     RVM_NEXT

; RVM_INPUT (opcode 67) and RVM_FN_MKI (CALLFN 30) are
; console/inline only: flagship 71-rvm-fileio.asm text
; verbatim, appended by the build transform.

; Editor-class direct handlers: not in the [V] image
; (70-ext1-edit.asm dropped; it needs INLINP from the
; interpreter a3 part).
AUTOH   BRA     SNSTUB
EDITH   BRA     SNSTUB
DELETEH BRA     SNSTUB
