; RVM high placement (R2.7 Batch A1): the LEFT$ / RIGHT$ /
; MID$ function tails, moved out of 71-rvm-s2.inc so the
; main runtime ends below the kernel-home window
; $7000-$71FF again after the WHILE batch grew the core.
; Sits above the file-family channel core ($7200) and
; below the unit load base $8000; build.py gates both.
; Included only in the rvm flavour, after 71-rvm-fileio.
; ORG $79D8 (was $7940, $7C00 before that, $7800 until
; 2026-12-07: twice now a growing 71-rvm-fileio has run
; past this ORG and this part silently overwrote its tail
; in the image -- asm68k-py rewinds on ORG without
; complaint.  The second time (fileio end $79C8 over ORG
; $7940, 136 bytes of INPUT's tail and MKI$, from the
; 2026-12-11 newline-tolerance growth) survived because
; build.py's rvm ORG gate matched 8-digit addresses against
; the 6-digit listing and never fired; the gate is one
; shared helper for every variant since 2026-12-17.
; $79D8 left a 16-byte gap past fileio's end ($79C8)
; and 16 bytes of headroom below $8000, after the
; 2026-12-17 shared-tail factoring shrank this part by
; 138 bytes and moved RVM_FN_FRE to the main tail.  The
; R1 FAC-image batch (same day) moved FN_FRE back here
; and lowered the ORG to $79C8, flush past fileio's end:
; the ORG gate now actually fires, so the zero gap is
; guarded, and the headroom below $8000 is 6 bytes.
; R2.12: the MBC2/word-length growth pushed fileio's end
; to $79F8 and hi past $8000; FN_SGN/FN_INT moved back to
; main (which had ~170 B) and the ORG rose to $79F8,
; flush again, headroom below $8000 ~20 B.
; R2.12a: OP_GO's invalid-slot select-error check (+14 B
; in the filecore) pushed fileio's end to $7A0A; the ORG
; rises flush past it again, headroom below $8000 is 2 B.
; R2.13 batch1a: FBUF/FSNAME moved to a side area, fileio
; end fell to $7908; the ORG drops flush past it, headroom
; below $8000 is 260 B.
        ORG     $7908

; --- DATA pool (typed stream, 2026-12-07) -------------------
; Items are even-sized so the DATA pointer stays even for
; MOVE.L: tag 0 = [0][pad][int32], tag 2 = [2][pad][FP
; image 8B], tag 1 = [1][len16 BE][bytes][pad to even],
; tag 3 = [3][pad] (the empty item) -- R2.12 MBC2 forms.
; Past the pool end (VMCTL+20)
; is ?OD.  RVM_RD_GET converts the item to the wanted type
; the way [R] re-parses item text per target: numeric wants
; run FIN over string items (lenient, "ABC" -> 0), string
; wants format numeric items (FOUT, spaces trimmed -- so a
; DATA 2.5E2 read into A$ gives "250" where [R] gives the
; raw "2.5E2"; documented subset deviation, manual sec. 9).
RVM_RD_TAG MOVEA.L VMCTL+12,A1  ; -> D0.B tag, A1 past it
        CMPA.L  VMCTL+20,A1
        BCC     ODERR           ; past end: ?OD
        MOVE.B  (A1)+,D0
        RTS

; RVM_RD_GET -- D5.B want: 0 numeric (FAC set), 1 string
; (A1 = bytes, D2.W = length).  Clobbers D0-D3, A0-A2, A6.
RVM_RD_GET BSR  RVM_RD_TAG
        TST.B   D5
        BEQ     RVM_RG_NUM
        CMPI.B  #1,D0
        BEQ     RVM_RG_S1
        CMPI.B  #3,D0
        BEQ     RVM_RG_S3
        TST.B   D0
        BEQ     RVM_RG_S0
        ADDQ.L  #1,A1           ; FP item -> FOUT (image form)
        MOVEA.L A1,A0
        BSR     LD_SLOT
        LEA     8(A1),A1
        MOVE.L  A1,VMCTL+12
        BRA     RVM_RG_FOUT
RVM_RG_S0 ADDQ.L #1,A1          ; int item -> FOUT
        MOVE.L  (A1)+,D0
        MOVE.L  A1,VMCTL+12
        BSR     SFLOAT32
RVM_RG_FOUT BSR FOUT            ; FBUFF = " 123 " style text
        LEA     FBUFF(A5),A1
RVM_RG_T1 CMPI.B #$20,(A1)      ; trim leading spaces
        BNE     RVM_RG_T2
        ADDQ.L  #1,A1
        BRA     RVM_RG_T1
RVM_RG_T2 MOVEA.L A1,A2
        MOVEQ   #0,D2
RVM_RG_T3 TST.B (A2)+
        BEQ     RVM_RG_T4
        ADDQ.W  #1,D2
        BRA     RVM_RG_T3
RVM_RG_T4 TST.W D2              ; trim trailing spaces
        BEQ     RVM_RG_RT
        CMPI.B  #$20,-1(A2)
        BNE     RVM_RG_RT
        SUBQ.W  #1,D2
        SUBQ.L  #1,A2
        BRA     RVM_RG_T4
RVM_RG_RT RTS
RVM_RG_S3 ADDQ.L #1,A1          ; empty item -> ""
        MOVE.L  A1,VMCTL+12
        LEA     FBUFF(A5),A1
        MOVEQ   #0,D2
        RTS
RVM_RG_S1 MOVEQ #0,D2           ; string item -> bytes
        MOVE.W  (A1)+,D2        ; length word (BE, MBC2)
        MOVE.L  A1,-(SP)
        MOVE.W  D2,-(SP)
        ADDA.W  D2,A1
        BTST    #0,D2
        BNE     RVM_RG_S1P      ; [1][len16][bytes]: pad when
        ADDQ.L  #1,A1           ; the total would be odd (len even)
RVM_RG_S1P MOVE.L A1,VMCTL+12
        MOVE.W  (SP)+,D2
        MOVEA.L (SP)+,A1
        RTS
RVM_RG_NUM TST.B D0
        BEQ     RVM_RG_N0
        CMPI.B  #2,D0
        BEQ     RVM_RG_N2
        CMPI.B  #3,D0
        BEQ     RVM_RG_N3
        MOVEQ   #0,D2           ; string item -> FIN over BUF
        MOVE.W  (A1)+,D2        ; length word (BE, MBC2)
        MOVE.L  A1,-(SP)
        MOVE.W  D2,-(SP)
        ADDA.W  D2,A1
        BTST    #0,D2
        BNE     RVM_RG_N1P      ; pad when len is even (above)
        ADDQ.L  #1,A1
RVM_RG_N1P MOVE.L A1,VMCTL+12
        MOVE.W  (SP)+,D2
        MOVEA.L (SP)+,A2
        LEA     BUF,A0
RVM_RG_N1C TST.W D2
        BEQ     RVM_RG_N1D
        MOVE.B  (A2)+,(A0)+
        SUBQ.W  #1,D2
        BRA     RVM_RG_N1C
RVM_RG_N1D CLR.B (A0)
        LEA     BUF,A6
        SUBA.L  #$01,A6
        BSR     CHRGET          ; D0 = first non-space
        CMPI.B  #$2B,D0         ; '+' / '-' sign?
        BEQ     RVM_RG_N1S
        CMPI.B  #$2D,D0
        BNE     RVM_RG_N1G
RVM_RG_N1S BSR  CHRGET          ; past the sign
RVM_RG_N1G CMPI.B #$2E,D0        ; '.' needs a digit after it
        BEQ     RVM_RG_N1T
        CMPI.B  #$30,D0
        BCS     SNERR           ; no mantissa digit: ?SN (as [R]
        CMPI.B  #$39,D0         ; DATRD, e.g. DATA ABC)
        BHI     SNERR
        BRA     RVM_RG_N1F
RVM_RG_N1T BSR  CHRGET
        CMPI.B  #$30,D0
        BCS     SNERR
        CMPI.B  #$39,D0
        BHI     SNERR
RVM_RG_N1F LEA  BUF,A6         ; rewind: INPFIN does sign+FIN
        SUBA.L  #$01,A6
        BSR     CHRGET
        BSR     INPFIN          ; sign + FIN -> FAC (A6 at
RVM_RG_N1J TST.B (A6)           ; the first trailing char)
        BEQ     RVM_RG_N1R
        CMPI.B  #$20,(A6)       ; spaces may trail
        BNE     SNERR           ; [R] DATRD wants ',' or end
        BSR     CHRGET
        BRA     RVM_RG_N1J
RVM_RG_N1R RTS
RVM_RG_N0 ADDQ.L #1,A1
        MOVE.L  (A1)+,D0
        MOVE.L  A1,VMCTL+12
        BRA     SFLOAT32
RVM_RG_N2 ADDQ.L #1,A1
        MOVEA.L A1,A0
        BSR     LD_SLOT         ; FP image item (MBC2)
        LEA     8(A1),A1
        MOVE.L  A1,VMCTL+12
        RTS
RVM_RG_N3 ADDQ.L #1,A1          ; empty item -> 0
        MOVE.L  A1,VMCTL+12
        MOVEQ   #0,D0
        BRA     SFLOAT32

; READ stores: scalar slot forms (49/50/68) and array
; element forms (70/71/72: INT index entry on the value
; stack, slot operand; element address via RVM_ELEM6/4).
RVM_READF BSR   RVM_SLOT
        MOVE.L  A0,-(SP)
        MOVEQ   #0,D5
        BSR     RVM_RD_GET
        MOVEA.L (SP)+,A0
        BSR     ST_SLOT_FP      ; FP form (INT DATA stores as FP)
        CLR.B   15(A0)
        BRA     RVM_NEXT

RVM_READI BSR   RVM_SLOT
        MOVE.L  A0,-(SP)
        MOVEQ   #0,D5
        BSR     RVM_RD_GET
        MOVEA.L (SP),A0
        LEA     8(A0),A0
        MOVE.L  A0,FORPNT(A5)
        BSR     STO_INT32
        MOVEA.L (SP)+,A0
        MOVE.B  #1,15(A0)
        BRA     RVM_NEXT

RVM_READS BSR   RVM_SLOT
        MOVE.L  A0,-(SP)
        MOVEQ   #1,D5
        BSR     RVM_RD_GET
        BSR     RVM_RD_CP       ; copy A1/D2 into (SP) desc
        MOVEA.L (SP)+,A1
        MOVE.B  #2,15(A1)
        BRA     RVM_NEXT

RVM_READFA SUBA.W #16,A4
        BSR     RVM_ELEM6
        MOVE.L  A1,-(SP)
        MOVEQ   #0,D5
        BSR     RVM_RD_GET
        MOVEA.L (SP)+,A0
        BSR     ST_SLOT_FP
        BRA     RVM_NEXT

RVM_READIA SUBA.W #16,A4
        BSR     RVM_ELEM4
        MOVE.L  A1,FORPNT(A5)
        MOVEQ   #0,D5
        BSR     RVM_RD_GET
        BSR     STO_INT32
        BRA     RVM_NEXT

RVM_READSA SUBA.W #16,A4
        BSR     RVM_ELEM6
        MOVE.L  A1,-(SP)
        MOVEQ   #1,D5
        BSR     RVM_RD_GET
        BSR     RVM_RD_CP
        ADDQ.L  #4,SP
        BRA     RVM_NEXT

; RVM_RD_CP -- copy the string at A1 (D2.W bytes) into a
; fresh arena string owned by the descriptor at (SP)
; (the caller parked the target descriptor; the return
; address sits above it, so the descriptor is at 4(SP)
; here).  Sets (desc) and 4(desc); tag byte is caller's.
RVM_RD_CP MOVE.L A1,-(SP)
        MOVE.W  D2,-(SP)
        MOVE.W  D2,D0
        MOVEA.L 10(SP),A1       ; owner (ret 4 + src 4 + len 2)
        BSR     RVM_ALLOC
        MOVE.W  (SP)+,D2
        MOVEA.L (SP)+,A2
        MOVEA.L 4(SP),A1        ; target descriptor
        MOVE.L  A0,(A1)
        MOVE.W  D2,D0           ; length word at +4/+5
        ROR.W   #8,D0
        MOVE.W  D0,4(A1)
        MOVE.W  #$00FF,6(A1)    ; pad 0, slot type $FF
        TST.W   D2
        BEQ     RVM_RD_CX
RVM_RD_CL MOVE.B (A2)+,(A0)+
        SUBQ.W  #1,D2
        BNE     RVM_RD_CL
RVM_RD_CX RTS

RVM_RESTORE MOVE.L VMCTL+16,VMCTL+12 ; 69: DATA ptr := base
        BRA     RVM_NEXT

; ONJMP 73 / ONGOSUB 74 (2026-12-07): operand count.B then
; count u32 code offsets.  The selector is the INT entry
; popped; GETBYTE's range (0-255 else ?FC, as [R]); 0 or
; past the count falls through.
RVM_ONJMP MOVEQ #0,D2
        BRA     RVM_ON
RVM_ONGOSUB MOVEQ #1,D2
RVM_ON  SUBA.W  #16,A4
        MOVE.L  8(A4),D0
        BMI     IQERR
        CMPI.L  #255,D0
        BHI     IQERR
        MOVEQ   #0,D1
        MOVE.B  (A3)+,D1        ; count
        TST.L   D0
        BEQ     RVM_ON_SK
        CMP.L   D1,D0
        BHI     RVM_ON_SK
        SUBQ.L  #1,D0
        LSL.L   #2,D0
        MOVEA.L A3,A0
        ADDA.L  D0,A0
        MOVEQ   #0,D0
        MOVE.B  (A0)+,D0
        LSL.L   #8,D0
        MOVE.B  (A0)+,D0
        LSL.L   #8,D0
        MOVE.B  (A0)+,D0
        LSL.L   #8,D0
        MOVE.B  (A0),D0
        LSL.L   #2,D1
        ADDA.L  D1,A3           ; return PC past the operands
        TST.B   D2
        BEQ     RVM_ON_GO
        MOVE.L  A3,-(SP)
RVM_ON_GO MOVEA.L VMCTL+32,A3
        ADDA.L  D0,A3
        BRA     RVM_NEXT
RVM_ON_SK LSL.L #2,D1
        ADDA.L  D1,A3
        BRA     RVM_NEXT

RVM_JMP MOVEQ   #0,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        MOVEA.L VMCTL+32,A3     ; code base (unit)
        ADDA.L  D0,A3
        BRA     RVM_NEXT

RVM_JFALSE MOVEQ #0,D1
        MOVE.B  (A3)+,D1
        LSL.L   #8,D1
        MOVE.B  (A3)+,D1
        LSL.L   #8,D1
        MOVE.B  (A3)+,D1
        LSL.L   #8,D1
        MOVE.B  (A3)+,D1
        SUBA.W  #16,A4
        TST.B   15(A4)
        BNE.S     RVM_JFI
        MOVE.B  4(A4),D0        ; FP: exponent (+4) 0 = false
        BEQ.S     RVM_JFT
        BRA     RVM_NEXT
RVM_JFI MOVE.L  8(A4),D0
        BNE     RVM_NEXT
RVM_JFT MOVEA.L VMCTL+32,A3     ; code base (unit)
        ADDA.L  D1,A3
        BRA     RVM_NEXT

RVM_GOSUB MOVEQ #0,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        MOVE.L  A3,-(SP)        ; return PC rides the CPU stack
        MOVEA.L VMCTL+32,A3     ; code base (unit)
        ADDA.L  D0,A3
        BRA     RVM_NEXT

RVM_RET MOVE.L  (SP)+,A3
        BRA     RVM_NEXT

; CALLIND 75 / UFCHK 76 (2026-12-07): DEF FN runtime
; registration.  The operand slot (an INT var) holds the
; current fragment address for the FN name, 0 = undefined.
; DEF stores its fragment address there when it executes,
; so redefinition and call-before-DEF behave as [R] (?UF).
RVM_UFCHK BSR   RVM_SLOT
        TST.L   8(A0)
        BEQ     UFERR
        BRA     RVM_NEXT
RVM_CALLIND BSR RVM_SLOT
        MOVE.L  8(A0),D0
        BEQ     UFERR
        MOVE.L  A3,-(SP)        ; return PC (RET discipline)
        MOVEA.L VMCTL+32,A3     ; code base (unit)
        ADDA.L  D0,A3
        BRA     RVM_NEXT

; (RVM_FN_FRE lives at the 71-rvm-s2.inc main tail since
; the 2026-12-17 overlap fix; FNTAB DC.L dispatch makes
; the placement free.)

RVM_FN_LEFT MOVEA.L A4,A2
        SUBA.W  #32,A2          ; base = string entry
        MOVEA.L (A2),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; source length word
        ROR.W   #8,D0
        MOVE.L  24(A2),D7       ; n argument
        BMI     RVM_END
        CMP.L   D0,D7
        BLS.S     RVM_FL_1
        MOVE.L  D0,D7
RVM_FL_1 MOVEQ  #0,D6
        BRA     RVM_FN_SUB

RVM_FN_RIGHT MOVEA.L A4,A2
        SUBA.W  #32,A2
        MOVEA.L (A2),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; source length word
        ROR.W   #8,D0
        MOVE.L  24(A2),D7
        BMI     RVM_END
        CMP.L   D0,D7
        BLS.S     RVM_FR_1
        MOVE.L  D0,D7
RVM_FR_1 MOVE.L D0,D6
        SUB.L   D7,D6           ; offset = len - n
        BRA     RVM_FN_SUB

RVM_FN_MID2 MOVEA.L A4,A2
        SUBA.W  #32,A2
        MOVEA.L (A2),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; source length word
        ROR.W   #8,D0
        MOVE.L  24(A2),D6       ; start (1-based)
        SUBQ.L  #1,D6           ; offset
        BMI     RVM_END
        CMP.L   D0,D6
        BCC.S     RVM_FM_E        ; start past end: ""
        MOVE.L  D0,D7
        SUB.L   D6,D7           ; rest of the string
        BRA     RVM_FN_SUB
RVM_FM_E MOVEQ  #0,D6
        MOVEQ   #0,D7
        BRA     RVM_FN_SUB

RVM_FN_MID3 MOVEA.L A4,A2
        SUBA.W  #48,A2
        MOVEA.L (A2),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; source length word
        ROR.W   #8,D0
        MOVE.L  24(A2),D6       ; start
        SUBQ.L  #1,D6
        BMI     RVM_END
        MOVE.L  40(A2),D7       ; length argument
        BMI     RVM_END
        CMP.L   D0,D6
        BCC     RVM_FM_E
        MOVE.L  D0,D1
        SUB.L   D6,D1           ; available
        CMP.L   D1,D7
        BLS.S     RVM_FM_1
        MOVE.L  D1,D7
RVM_FM_1                        ; falls into RVM_FN_SUB (the BRA
                                ; was word-form disp 2 = fall-
                                ; through; hi is full, 2026-12-07)

; --- substring family ---------------------------------------------------
; FN_SUB: in A2 = base (string) entry, D6.L = offset,
; D7.L = result length (>= 0).  Allocates the result into the
; base entry's inline descriptor and finishes the call.
RVM_FN_SUB MOVEA.L (A2),A1      ; source descriptor
        MOVE.L  A2,-(SP)
        MOVE.L  A1,-(SP)
        MOVE.W  D7,D0
        LEA     8(A2),A1        ; owner = base inline descriptor
        BSR     RVM_ALLOC       ; A0 = result data
        MOVE.L  A0,-(SP)
        MOVEA.L 4(SP),A1        ; source descriptor (post-GC)
        MOVEA.L (A1),A0         ; source data
        ADDA.L  D6,A0
        MOVEA.L (SP),A1         ; destination
        MOVE.L  D7,D2
        BEQ.S     RVM_SB_D
RVM_SB_L MOVE.B (A0)+,(A1)+
        SUBQ.L  #1,D2
        BNE     RVM_SB_L
RVM_SB_D MOVE.L (SP)+,D0        ; result data
        MOVE.L  (SP)+,A1        ; (discard)
        MOVE.L  (SP)+,A2        ; base entry
        MOVE.L  D0,8(A2)
        MOVE.W  D7,D0           ; length word at +12/+13
        ROR.W   #8,D0
        MOVE.W  D0,12(A2)
        CLR.B   14(A2)          ; pad
        LEA     8(A2),A0
        MOVE.L  A0,(A2)
        MOVE.B  #2,15(A2)
        LEA     16(A2),A4       ; (2026-12-07: was MOVEA+ADDA)
        BRA     RVM_NEXT

; --- moved from 71-rvm-s2.inc (2026-12-07) -----------------------
; Element addressing, array ops and string-entry building.
; INLIN cursor editing grew the shared core past the $7000
; kernel-home window; hi has the room.  TAB/FNTAB entries are
; DC.L, so the move is placement-only.

; --- element addressing -------------------------------------------
; Entry: A4 -> popped index entry.  Reads the slot operand,
; returns A1 = element address.  Clobbers D0-D2.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
RVM_ELEM6 BSR   RVM_SLOT        ; A0 = array slot (name kept;
        MOVE.L  8(A4),D0        ; index; element stride is 8
        LSL.L   #3,D0           ; since R2.11, was 6)
        BRA.S   RVM_ELEM_T
RVM_ELEM4 BSR   RVM_SLOT
        MOVE.L  8(A4),D0
        LSL.L   #2,D0           ; 4x stride
RVM_ELEM_T MOVEA.L 8(A0),A1     ; array base (set by DIMARR)
        ADDA.L  D0,A1
        RTS

RVM_PUSHAF SUBA.W #16,A4
        BSR     RVM_ELEM6
        MOVE.L  (A1),(A4)       ; element slot image -> entry
        MOVE.L  4(A1),4(A4)
        CLR.B   15(A4)
        BRA     RVM_ADV16

RVM_PUSHAS SUBA.W #16,A4
        BSR     RVM_ELEM6
        MOVE.L  A1,(A4)         ; descptr = element descriptor
        MOVE.B  #2,15(A4)
        BRA     RVM_ADV16

RVM_PUSHAI SUBA.W #16,A4
        BSR     RVM_ELEM4
        MOVE.L  (A1),8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16

RVM_STOREAF SUBA.W #16,A4
        MOVEA.L A4,A2           ; value entry
        SUBA.W  #16,A4          ; index entry
        BSR     RVM_ELEM6
        MOVE.L  (A2),(A1)       ; FAC image -> element slot
        MOVE.L  4(A2),4(A1)
        CLR.B   7(A1)           ; slot type 0 = FP
        BRA     RVM_NEXT

RVM_STOREAI SUBA.W #16,A4
        MOVEA.L A4,A2
        SUBA.W  #16,A4
        BSR     RVM_ELEM4
        MOVE.L  8(A2),(A1)
        BRA     RVM_NEXT

RVM_STOREAS SUBA.W #16,A4
        MOVEA.L A4,A2           ; value (string) entry
        SUBA.W  #16,A4          ; index entry
        BSR     RVM_ELEM6       ; A1 = element descriptor
        BSR     RVM_PUTSTR
        BRA     RVM_NEXT

RVM_DIMARR BSR  RVM_SLOT        ; A0 = slot
        MOVEQ   #0,D1
        MOVE.B  (A3)+,D1        ; stride operand (MBC2 unit
                                ; form: 8 = FP/string, 4 = %)
        MOVEQ   #0,D2
        MOVE.B  (A3)+,D2
        LSL.W   #8,D2
        MOVE.B  (A3)+,D2        ; element count
        MULU.W  D1,D2           ; bytes = count * stride
        MOVE.L  VMCTL+8,D0      ; array low-water (arrays
        SUB.L   D2,D0           ; descend from ARENAE: the new
        CMP.L   VMCTL+4,D0      ; base must stay at/above the
        BLO     RVM_END         ; string bump)
        MOVE.L  D0,VMCTL+8
        MOVE.L  D0,8(A0)        ; descriptor := base
        MOVEA.L D0,A1
RVM_DM_L TST.L  D2
        BEQ     RVM_NEXT
        CLR.B   (A1)+
        SUBQ.L  #1,D2
        BRA     RVM_DM_L

; --- string variables ----------------------------------------------
RVM_PUSHVS BSR  RVM_SLOT
        MOVE.L  A0,(A4)         ; descptr = the variable's own
        MOVE.B  #2,15(A4)       ; descriptor (GC-safe, see head)
        BRA     RVM_ADV16

RVM_PUSHSTR MOVEQ #0,D2
        MOVE.B  (A3)+,D2        ; spool index
        MOVEA.L VMCTL+28,A0     ; string pool base (unit)
RVM_PST_L TST.W D2
        BEQ.S     RVM_PST_F
        MOVE.W  (A0)+,D1
        ADDA.W  D1,A0
        BTST    #0,D1
        BEQ.S     RVM_PST_1
        ADDQ.L  #1,A0
RVM_PST_1 SUBQ.W #1,D2
        BRA     RVM_PST_L
RVM_PST_F MOVE.W (A0)+,D1       ; length
        BSR.S     RVM_MKSE        ; entry := this string
        BRA     RVM_NEXT

; --- build a string value entry at A4 --------------------------
; In: A0 = data pointer, D1.W = length.  The entry
; gets an inline descriptor at +8 and the string tag; A4
; advances past it.  Shared by PUSHSTR and POPUSTR (the
; R2.6a catch-up needed the image room: the rvm image sits
; at the $7000 kernel-home ceiling).
RVM_MKSE MOVE.L A0,8(A4)         ; inline desc: data ptr
        ROR.W   #8,D1           ; inline desc: length word
        MOVE.W  D1,12(A4)
        CLR.B   14(A4)          ; pad
        LEA     8(A4),A0
        MOVE.L  A0,(A4)         ; descptr = inline descriptor
        MOVE.B  #2,15(A4)
        ADDA.W  #16,A4
        RTS


; --- PEEK/DEEK/LEEK function handlers (moved from
; 71-rvm-s2.inc 2026-12-07: 104 B of main-runtime
; headroom; reached only through FNTAB DC.L entries,
; all outbound calls are word-form BSR/BRA) ----------
RVM_FN_PEEK SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     PEEKFN          ; FACINT := the byte (INT result)
        BSR     FAC2INT         ; INT passes through (see CVTFI)
        BRA     RVM_PUSHFI

RVM_FN_DEEK SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     DEEKFN          ; INT result in FACINT
        BRA     RVM_PUSHFI

RVM_FN_LEEK SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     LEEKFN          ; INT (lazy) or FP result:
        BRA     RVM_PUSHFAC     ; PUSHFAC materialises either

; RVM_FN_FRE moved here from the 71-rvm-s2.inc main tail
; 2026-12-17 (R1 FAC-image batch: main room for the image
; helpers; FNTAB DC.W dispatch makes the placement free).
RVM_FN_FRE SUBA.W #16,A4        ; argument discarded
        BSR     RVM_GC
        MOVE.L  VMCTL+8,D0
        SUB.L   VMCTL+4,D0      ; shared-pool free bytes
        BSR     UFLOAT
        BRA     RVM_PUSHFAC
