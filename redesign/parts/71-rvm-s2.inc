;=====================================================================
; R3 S2 additions: strings (descriptor-pointer stack entries),
; arrays, GOSUB, functions, memory ops, and the VM string arena
; with its sliding GC.
;
; String stack entry layout (16B, tag byte at +15 = 2):
;   +0  descriptor POINTER (not a copy): it addresses either a
;       variable/array-element descriptor or the entry's own
;       inline descriptor at +8 -- so a GC move updates exactly
;       one descriptor and every stack reference stays valid.
;   +8  inline descriptor (data ptr long at +8, length word
;       at +12/+13, pad at +14) for literals and computed
;       results; its +7 byte is the entry tag at +15.
; A descriptor is the 8-byte slot image: +0 data ptr,
; +4/+5 length word (max 65535, R2.12), +6 pad, +7 $FF.
; Arena block: [owner descriptor address 4B][length 2B][data],
; padded to even; the data pointer in the descriptor points
; just past the 6-byte header.  A block is live iff the
; descriptor named in its header still points at it -- the
; sliding GC below walks blocks in address order and compacts
; the live ones down, updating their descriptors.
; String assignment follows PUTSTR: a temp-owned source is
; taken over (header owner rewritten to the target), a
; variable-owned source is copied.
;=====================================================================

; (2026-12-07: the element-addressing / array-op /
; string-entry chunk that headed this file moved to
; 71-rvm-hi.asm -- cursor editing in INLIN pushed the
; main runtime past the $7000 kernel-home window.)

RVM_STOREVS SUBA.W #16,A4
        MOVEA.L A4,A2           ; source entry
        BSR     RVM_SLOT
        MOVEA.L A0,A1           ; target descriptor
        BSR.S     RVM_PUTSTR
        BRA     RVM_NEXT

RVM_PRINTS SUBA.W #16,A4
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; length word
        ROR.W   #8,D1
        MOVEA.L (A0),A0         ; data
        TST.W   D1
        BEQ     RVM_NEXT
RVM_PRS_L MOVE.B (A0)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D1
        BNE     RVM_PRS_L
        BRA     RVM_NEXT

; --- PUTSTR analogue -------------------------------------------------
; In: A1 = target descriptor, A2 = source stack entry.
; Temp-owned source (header owner == the entry's inline
; descriptor): take over.  Anything else with arena data:
; copy.  Non-arena data (literal): share the descriptor.
RVM_PUTSTR MOVE.L A1,-(SP)
        MOVEA.L (A2),A0         ; source descriptor
        MOVE.L  (A0),D0         ; data pointer
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; length word
        ROR.W   #8,D1
        CMP.L   #ARENAB,D0
        BCS.S     PST_TAKE
        CMP.L   #ARENAE,D0
        BCC.S     PST_TAKE
        MOVEA.L D0,A0
        MOVE.L  -6(A0),D2       ; header owner
        LEA     8(A2),A0
        CMP.L   A0,D2
        BNE.S     PST_COPY        ; not temp-owned: copy
PST_TAKE MOVEA.L (A2),A0        ; source descriptor
        MOVEA.L (SP),A1         ; target
        MOVE.L  (A0),(A1)
        MOVE.W  4(A0),4(A1)     ; length word (both bytes)
        MOVE.W  #$00FF,6(A1)    ; pad 0, slot type $FF
        MOVE.L  (A0),D0         ; header owner := target, when
        CMP.L   #ARENAB,D0      ; the data lives in the arena
        BCS.S     PST_DONE
        CMP.L   #ARENAE,D0
        BCC.S     PST_DONE
        MOVEA.L D0,A0
        MOVE.L  A1,-6(A0)
PST_DONE ADDQ.L #4,SP
        RTS
PST_COPY MOVE.L D0,-(SP)        ; source data
        MOVE.W  D1,-(SP)        ; length
        MOVE.W  D1,D0
        MOVEA.L 6(SP),A1        ; owner = target descriptor
        BSR.S     RVM_ALLOC       ; A0 = new data
        MOVE.L  A0,-(SP)
        MOVE.L  (SP)+,D0        ; new data
        MOVE.W  (SP)+,D2        ; length
        MOVEA.L (SP)+,A0        ; source data
        MOVEA.L D0,A1           ; destination
        MOVE.W  D2,D3
        BEQ.S     PST_CP2
PST_CP1 MOVE.B  (A0)+,(A1)+
        SUBQ.W  #1,D3
        BNE     PST_CP1
PST_CP2 MOVEA.L (SP)+,A1        ; target descriptor
        MOVE.L  D0,(A1)
        MOVE.W  D2,D0           ; length word at +4/+5
        ROR.W   #8,D0
        MOVE.W  D0,4(A1)
        MOVE.W  #$00FF,6(A1)    ; pad 0, slot type $FF
        RTS

; --- arena allocation ------------------------------------------------
; In: D0.W = length, A1 = owner descriptor address.
; Out: A0 = data pointer.  One GC retry, then ?OM (to READY).
RVM_ALLOC MOVEQ #0,D2           ; length (long-clean: AL_ATT
        MOVE.W  D0,D2           ; adds the size as a LONG, and
        MOVEQ   #0,D1           ; the GC retry restores these
        MOVE.W  D0,D1           ; registers whole -- a caller-
        ADDQ.W  #7,D1           ; supplied high word once made
        ANDI.W  #$FFFE,D1       ; every allocation "fail" with
                                ; the arena nearly empty)
        BSR.S     RVM_AL_ATT
        BEQ.S     RVM_AL_OK
        MOVE.L  A1,-(SP)
        MOVE.L  D2,-(SP)
        MOVE.L  D1,-(SP)
        BSR.S     RVM_GC
        MOVE.L  (SP)+,D1
        MOVE.L  (SP)+,D2
        MOVE.L  (SP)+,A1
        BSR.S     RVM_AL_ATT
        BNE     RVM_END         ; still full: ?OM, spike-style
RVM_AL_OK RTS
RVM_AL_ATT MOVE.L VMCTL+4,A0   ; bump
        MOVE.L  A0,D0
        ADD.L   D1,D0
        CMP.L   VMCTL+8,D0      ; must stay at/below the array
        BHI.S     RVM_AL_F        ; low-water (shared pool)
        MOVE.L  D0,VMCTL+4
        MOVE.L  A1,(A0)         ; header: owner
        MOVE.W  D2,4(A0)        ; header: length
        ADDQ.L  #6,A0           ; data pointer
        MOVEQ   #0,D0           ; Z=1: ok
        RTS
RVM_AL_F MOVEQ  #1,D0           ; Z=0: full
        RTS

; --- sliding GC -------------------------------------------------------
; Walks arena blocks in address order; a block is live iff its
; header's owner descriptor still points at it.  Live blocks
; are compacted down to ARENAB and their descriptors updated.
; Clobbers D0-D3, A0, A1.  Preserves A2-A5.
RVM_GC  MOVE.L  #ARENAB,VMCTL+16        ; write pointer
        MOVE.L  #ARENAB,VMCTL+20        ; block pointer
RVM_GC_L MOVE.L VMCTL+20,A0
        CMP.L   VMCTL+4,A0
        BCC.S     RVM_GC_D
        MOVEQ   #0,D3
        MOVE.W  4(A0),D3        ; length
        ADDQ.L  #7,D3
        BCLR    #0,D3           ; block size: header+data, even
        MOVE.L  (A0),A1         ; owner descriptor
        MOVE.L  A0,D0
        ADDQ.L  #6,D0           ; this block's data address
        CMP.L   (A1),D0
        BNE.S     RVM_GC_S        ; stale: skip (space reclaimed)
        MOVE.L  VMCTL+16,D1
        CMP.L   VMCTL+20,D1
        BEQ.S     RVM_GC_N        ; already in place
        MOVE.L  A1,-(SP)
        MOVE.L  D3,-(SP)
        MOVE.L  VMCTL+16,A1     ; destination
RVM_GC_CP MOVE.B (A0)+,(A1)+
        SUBQ.L  #1,D3
        BNE     RVM_GC_CP
        MOVE.L  (SP)+,D3
        MOVE.L  (SP)+,A1
        MOVE.L  VMCTL+16,D0
        ADDQ.L  #6,D0
        MOVE.L  D0,(A1)         ; descriptor := new data address
RVM_GC_N MOVE.L VMCTL+16,D0
        ADD.L   D3,D0
        MOVE.L  D0,VMCTL+16     ; write pointer += block size
RVM_GC_S MOVE.L VMCTL+20,D0
        ADD.L   D3,D0
        MOVE.L  D0,VMCTL+20     ; block pointer += block size
        BRA     RVM_GC_L
RVM_GC_D MOVE.L VMCTL+16,VMCTL+4        ; bump := write pointer
        RTS

; --- concatenation -----------------------------------------------------
RVM_CATS MOVE.L A3,-(SP)        ; save VM PC
        SUBA.W  #16,A4
        MOVEA.L A4,A2           ; right entry
        SUBA.W  #16,A4
        MOVEA.L A4,A1           ; left entry
        MOVEA.L (A1),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; left length word
        ROR.W   #8,D0
        MOVEA.L (A2),A0
        MOVEQ   #0,D1
        MOVE.W  4(A0),D1        ; right length word
        ROR.W   #8,D1
        MOVE.W  D0,D2
        ADD.W   D1,D2           ; total
        BCS     LSERR           ; over 65535: ?LS ERROR (R2.12)
        MOVE.L  A1,-(SP)
        MOVE.L  A2,-(SP)
        MOVE.W  D2,-(SP)        ; total
        LEA     8(A1),A1        ; owner = left inline descriptor
        MOVE.W  D2,D0
        BSR     RVM_ALLOC       ; A0 = result data
        MOVE.L  A0,-(SP)        ; stack: data,total,A2,A1
        MOVEA.L (SP),A3         ; destination cursor
        MOVEA.L 10(SP),A1       ; left entry
        MOVEA.L (A1),A0
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A0
        BEQ.S     RVM_CT_R
RVM_CT_L MOVE.B (A0)+,(A3)+
        SUBQ.W  #1,D2
        BNE     RVM_CT_L
RVM_CT_R MOVEA.L 6(SP),A2       ; right entry
        MOVEA.L (A2),A0
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A0
        BEQ.S     RVM_CT_D
RVM_CT_RL MOVE.B (A0)+,(A3)+
        SUBQ.W  #1,D2
        BNE     RVM_CT_RL
RVM_CT_D MOVE.W 4(SP),D2        ; total length
        MOVE.L  (SP)+,D0        ; result data
        ADDQ.L  #2,SP           ; drop total
        MOVE.L  (SP)+,A2        ; (discard)
        MOVE.L  (SP)+,A1        ; left entry
        MOVE.L  D0,8(A1)        ; inline desc: data
        ROR.W   #8,D2           ; inline desc: length word
        MOVE.W  D2,12(A1)
        CLR.B   14(A1)          ; pad (+15 is the entry tag)
        LEA     8(A1),A0
        MOVE.L  A0,(A1)         ; descptr = inline descriptor
        MOVE.B  #2,15(A1)
        ADDA.W  #16,A4
        MOVE.L  (SP)+,A3        ; restore VM PC
        BRA     RVM_NEXT

; --- string compare ------------------------------------------------------
RVM_CMPS MOVEQ  #0,D3
        MOVE.B  (A3)+,D3        ; relation code
        SUBA.W  #16,A4
        MOVEA.L A4,A2           ; right entry
        SUBA.W  #16,A4          ; left entry (result lands here)
        MOVEA.L (A4),A0         ; left descriptor
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; left length word
        ROR.W   #8,D2
        MOVEA.L (A0),A1         ; left data
        MOVEA.L (A2),A0         ; right descriptor
        MOVEQ   #0,D4
        MOVE.W  4(A0),D4        ; right length word
        ROR.W   #8,D4
        MOVEA.L (A0),A0         ; right data
        MOVE.W  D2,D5           ; D5 = min length
        CMP.W   D4,D5
        BLS.S     RVM_SC_N
        MOVE.W  D4,D5
RVM_SC_N TST.W  D5
        BEQ.S     RVM_SC_LEN
        MOVE.B  (A1)+,D0
        CMP.B   (A0)+,D0
        BNE.S     RVM_SC_NE
        SUBQ.W  #1,D5
        BRA     RVM_SC_N
RVM_SC_NE BCS.S   RVM_SC_LT       ; left byte < right byte
        MOVEQ   #-1,D0
        BRA     RVM_CM_TAIL
RVM_SC_LEN CMP.W D4,D2
        BEQ.S     RVM_SC_EQ
        BCS.S     RVM_SC_LT
        MOVEQ   #-1,D0
        BRA     RVM_CM_TAIL
RVM_SC_LT MOVEQ #1,D0
        BRA     RVM_CM_TAIL
RVM_SC_EQ MOVEQ #0,D0
        BRA     RVM_CM_TAIL

; --- control flow ---------------------------------------------------------
; RVM_GOSUB / RVM_RET live in 71-rvm-hi.asm (2026-12-07).


; --- memory ops -------------------------------------------------------------
RVM_GETADR SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     GETADR          ; A0 = physical address
        MOVE.L  A0,8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_POKEB SUBA.W #16,A4         ; value entry
        MOVE.L  8(A4),D0
        BMI     RVM_END
        CMPI.L  #255,D0
        BHI     RVM_END
        SUBA.W  #16,A4          ; address entry
        MOVEA.L 8(A4),A0
        MOVE.B  D0,(A0)
        BRA     RVM_NEXT

RVM_DOKEW SUBA.W #16,A4
        MOVE.L  8(A4),D0
        BMI     RVM_END
        CMPI.L  #65535,D0
        BHI     RVM_END
        SUBA.W  #16,A4
        MOVEA.L 8(A4),A0
        MOVE.L  D0,D1
        LSR.L   #8,D1
        MOVE.B  D1,(A0)         ; big-endian, byte by byte
        MOVE.B  D0,1(A0)
        BRA     RVM_NEXT

; LOKE (op 61, 2026-12-04): store the full 32-bit pattern.
; No range check — every INT pattern is a valid long.  Byte
; stores, big-endian, in the DOKEW style.
RVM_LOKEL SUBA.W #16,A4         ; value entry
        MOVE.L  8(A4),D0
        SUBA.W  #16,A4          ; address entry
        MOVEA.L 8(A4),A0
        MOVE.L  D0,D1
        SWAP    D1              ; high word -> low word
        MOVE.L  D1,D2
        LSR.L   #8,D2
        MOVE.B  D2,(A0)         ; bits 31..24
        MOVE.B  D1,1(A0)        ; bits 23..16
        MOVE.L  D0,D1
        LSR.L   #8,D1
        MOVE.B  D1,2(A0)        ; bits 15..8
        MOVE.B  D0,3(A0)        ; bits 7..0
        BRA     RVM_NEXT

; DATA pool handlers (READF/READI/READS/RESTORE) live in
; 71-rvm-hi.asm: the typed-stream growth pushed the main
; runtime into the $7000 kernel window (2026-12-07).

; --- function dispatch -------------------------------------------------------
; R2.8 Step4: word-offset table (as RVM_TAB) plus a
; range guard -- an out-of-range FN index is an
; abnormal stop instead of a wild table read.
RVM_CALLFN MOVEQ #0,D0
        MOVE.B  (A3)+,D0
        CMPI.W  #34,D0          ; FN indices 0..33
        BCC     RVM_END
        ADD.W   D0,D0
        LEA     RVM_FNTAB(PC),A0
        MOVE.W  (A0,D0.W),D0
        EXT.L   D0
        ADDA.L  D0,A0
        JMP     (A0)

RVM_FNTAB DC.W  RVM_FN_LEN-RVM_FNTAB ; 0
        DC.W    RVM_FN_ASC-RVM_FNTAB ; 1
        DC.W    RVM_FN_CHR-RVM_FNTAB ; 2
        DC.W    RVM_FN_VAL-RVM_FNTAB ; 3
        DC.W    RVM_FN_INT-RVM_FNTAB ; 4
        DC.W    RVM_FN_ABS-RVM_FNTAB ; 5
        DC.W    RVM_FN_PEEK-RVM_FNTAB ; 6
        DC.W    RVM_FN_DEEK-RVM_FNTAB ; 7
        DC.W    RVM_FN_LEEK-RVM_FNTAB ; 8
        DC.W    RVM_FN_USR-RVM_FNTAB ; 9
        DC.W    RVM_FN_FRE-RVM_FNTAB ; 10
        DC.W    RVM_FN_MID2-RVM_FNTAB ; 11
        DC.W    RVM_FN_MID3-RVM_FNTAB ; 12
        DC.W    RVM_FN_LEFT-RVM_FNTAB ; 13
        DC.W    RVM_FN_RIGHT-RVM_FNTAB ; 14
        DC.W    RVM_FN_SHL-RVM_FNTAB ; 15 (R2.6 batch 1)
        DC.W    RVM_FN_SHR-RVM_FNTAB ; 16
        DC.W    RVM_END-RVM_FNTAB ; 17 (ROL retired R2.7 2026-12-06)
        DC.W    RVM_END-RVM_FNTAB ; 18 (ROR retired R2.7 2026-12-06)
        DC.W    RVM_FN_HEX-RVM_FNTAB ; 19 (R2.6 batch 2)
        DC.W    RVM_FN_BIN-RVM_FNTAB ; 20
        DC.W    RVM_FN_INSTR2-RVM_FNTAB ; 21 (R2.6 batch 5)
        DC.W    RVM_FN_INSTR3-RVM_FNTAB ; 22
        DC.W    RVM_FN_SPACE-RVM_FNTAB ; 23
        DC.W    RVM_FN_STR-RVM_FNTAB ; 24 (R2.6 chunk 2)
        DC.W    RVM_FN_ROL16-RVM_FNTAB ; 25 (R2.6a catch-up)
        DC.W    RVM_FN_ROR16-RVM_FNTAB ; 26
        DC.W    RVM_END-RVM_FNTAB ; 27 (ROL8 retired 2026-12-04)
        DC.W    RVM_END-RVM_FNTAB ; 28 (ROR8 retired 2026-12-04)
        DC.W    RVM_FN_EOF-RVM_FNTAB ; 29 EOF (2026-12-06 VM file
        DC.W    RVM_FN_MKI-RVM_FNTAB ; 30 MKI$ family)
        DC.W    RVM_FN_INPS-RVM_FNTAB ; 31 INPUT$ (2026-12-07)
        DC.W    RVM_FN_SGN-RVM_FNTAB ; 32 SGN (2026-12-07)
        DC.W    RVM_FN_STRG-RVM_FNTAB ; 33 STRING$ (2026-12-07)

; --- shifts / rotates (R2.6 batch 1): F(value, count), INT ---
; SHR is logical (the interpreter's ruling).  The count is
; masked to 5 bits.  Both arguments arrive as INT entries
; (the compiler converts with CVTFI); the result overwrites
; the first entry and the second is popped.
RVM_FN_SHL MOVEQ #0,D7
        BRA.S     RVM_FNSH
RVM_FN_SHR MOVEQ #1,D7
                                ; (falls through; the 32-bit
                                ; rotates ROL/ROR were retired
                                ; R2.7 2026-12-06, FI 17/18 now
                                ; point at RVM_END)
RVM_FNSH MOVEA.L A4,A2
        SUBA.W  #32,A2          ; base = first argument entry
        MOVE.L  24(A2),D6       ; count
        ANDI.L  #$0000001F,D6   ; count mod 32
        MOVE.L  8(A2),D5        ; value
        TST.B   D7
        BEQ.S     FNSH_L
        LSR.L   D6,D5
        BRA.S     FNSH_ST
FNSH_L  LSL.L   D6,D5
FNSH_ST MOVE.L  D5,8(A2)        ; result over the first entry
        SUBA.W  #16,A4          ; pop the second entry
        BRA     RVM_NEXT

; --- width rotates (R2.6a catch-up): the interpreter item-4
; semantics at 16 bits: the value is masked to the width,
; the count is taken mod the width, the rotate runs in the
; low word, and the result is the zero-extended INT
; (never negative, unlike the 32-bit forms).  (The 8-bit
; forms ROL8/ROR8 were retired 2026-12-04, diet ledger B1;
; FI 27/28 now point at RVM_END.)
RVM_FN_ROL16 MOVEQ #4,D7
        BRA.S     RVM_FNSHW
RVM_FN_ROR16 MOVEQ #5,D7
                                ; (falls through)
RVM_FNSHW LEA   -32(A4),A2        ; base = first argument entry
        MOVEQ   #0,D6
        MOVE.B  27(A2),D6       ; count (its low byte decides:
                                ; mod 16)
        MOVEQ   #0,D5
        MOVE.W  10(A2),D5       ; value low word, zero-extended
        ANDI.B  #$0F,D6         ; count mod 16
        CMPI.B  #4,D7
        BEQ.S     FNSHW_RL
        ROR.W   D6,D5
        BRA.S   FNSH_ST
FNSHW_RL ROL.W  D6,D5
        BRA.S   FNSH_ST

; --- HEX$ / BIN$ (R2.6 batch 2): F(value) -> string ---------
; The argument arrives as an INT entry (the compiler converts
; with CVTFI); its 32-bit pattern is written as digit text
; with no leading zeros (zero is "0"), mirroring the
; interpreter's FE_HEX / FE_BIN.  Digits are built in a stack
; scratch, then copied into an ALLOC'd string, like CHR$.
RVM_FN_HEX MOVEQ #0,D7          ; mode 0 = hex
        BRA.S     RVM_FNHXB
RVM_FN_BIN MOVEQ #1,D7          ; mode 1 = binary
RVM_FNHXB SUBA.W #16,A4         ; the argument entry
        MOVE.L  8(A4),D5        ; its 32-bit pattern
        SUBA.W  #40,SP          ; digit scratch (32 max + slack)
        MOVEA.L SP,A2           ; build cursor
        TST.B   D7
        BNE.S     FNHX_BIN
        MOVEQ   #8,D4           ; 8 nibbles
FNHX_HL ROL.L   #4,D5           ; next nibble into the low 4
        MOVE.B  D5,D0
        ANDI.B  #$0F,D0
        CMPI.B  #9,D0
        BLS.S     FNHX_D9
        ADDI.B  #'A'-10,D0
        BRA.S     FNHX_ST
FNHX_D9 ADDI.B  #'0',D0
FNHX_ST MOVE.B  D0,(A2)+
        SUBQ.B  #1,D4
        BNE     FNHX_HL
        MOVEQ   #8,D6           ; total width
        BRA.S     FNHX_TRIM
FNHX_BIN MOVEQ  #32,D4          ; 32 bits
FNHX_BL ROL.L   #1,D5           ; next bit into bit 0
        MOVE.B  D5,D0
        ANDI.B  #$01,D0
        ADDI.B  #'0',D0
        MOVE.B  D0,(A2)+
        SUBQ.B  #1,D4
        BNE     FNHX_BL
        MOVEQ   #32,D6          ; total width
FNHX_TRIM MOVEA.L SP,A1         ; strip leading zeros, but
        MOVE.W  D6,D4           ; keep at least one digit
FNHX_TL CMPI.W  #1,D4
        BLS.S     FNHX_GO
        CMPI.B  #'0',(A1)
        BNE.S     FNHX_GO
        ADDQ.W  #1,A1
        SUBQ.W  #1,D4
        BRA     FNHX_TL
FNHX_GO MOVE.W  D4,D0           ; length (D4/D6 survive ALLOC)
        LEA     8(A4),A1        ; owner = inline descriptor
        BSR     RVM_ALLOC       ; A0 = data (clobbers D0-D3)
        MOVE.L  A0,8(A4)        ; descriptor: data pointer
        MOVE.B  D4,12(A4)       ; descriptor: length word
        CLR.B   13(A4)          ; high byte (byte stores:
        CLR.B   14(A4)          ; pad; a word at +13 is odd)
        MOVEA.L SP,A1           ; trimmed digits sit at the
        MOVEQ   #0,D1           ; scratch base + (total - len)
        MOVE.W  D6,D1
        SUB.W   D4,D1
        ADDA.W  D1,A1
        MOVE.W  D4,D3
FNHX_PL MOVE.B  (A1)+,(A0)+     ; copy the digits out
        SUBQ.W  #1,D3
        BNE     FNHX_PL
        ADDA.W  #40,SP
        LEA     8(A4),A0
        MOVE.L  A0,(A4)         ; descriptor self-pointer
        MOVE.B  #2,15(A4)       ; string tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

; --- INSTR (R2.6 batch 5): FN 21 = (target$, seek$),
; FN 22 = (start, target$, seek$) -> INT.  Mirrors the
; interpreter's FE_INSTR: start defaults to 1; below 1 is
; ?FC, above 65535 is ?IQ (R2.12 word ceiling); an
; empty seek matches at start; a start beyond the target
; finds nothing.  No allocation: both descriptors are read
; directly, and the result overwrites the first entry.
; The VM PC rides the CPU stack during the search (A3 is
; the target cursor: a word index sign-extends past 32767).
RVM_FN_INSTR2 SUBA.W #32,A4     ; A4 = the target entry
        MOVEA.L (A4),A0         ; target descriptor
        MOVEA.L 16(A4),A1       ; seek descriptor
        MOVEQ   #1,D3           ; start = 1
        MOVEA.L A4,A2           ; result entry = the first
        BRA.S     RVM_INSGO
RVM_FN_INSTR3 SUBA.W #48,A4     ; A4 = the start entry
        MOVE.L  8(A4),D3        ; start (INT entry)
        BLE     FCERR           ; start < 1: ?FC ERROR
        CMPI.L  #65535,D3
        BHI     IQERR           ; beyond the ceiling: ?IQ ERROR
        MOVEA.L 16(A4),A0       ; target descriptor
        MOVEA.L 32(A4),A1       ; seek descriptor
        MOVEA.L A4,A2           ; result entry = the first
RVM_INSGO MOVE.L A3,-(SP)       ; park the VM PC (A3 = cursor)
        MOVE.L  A2,-(SP)        ; and the result entry (A2 = seek
                                ; cursor in the inner loop)
        MOVEQ   #0,D6
        MOVE.W  4(A1),D6        ; D6.W = seek length word
        ROR.W   #8,D6
        MOVEA.L (A1),A1         ; seek data
        MOVEQ   #0,D7
        MOVE.W  4(A0),D7        ; D7.W = target length word
        ROR.W   #8,D7
        MOVEA.L (A0),A0         ; target data
        MOVEQ   #0,D4           ; D4.W = result (0 = not found)
        TST.W   D7
        BEQ.S     RVM_INSD        ; empty target: 0
        CMP.W   D7,D3
        BHI.S     RVM_INSD        ; start beyond the target: 0
        TST.W   D6
        BEQ.S     RVM_INSH0       ; empty seek: matches at start
        CMP.W   D6,D7
        BCS.S     RVM_INSD        ; seek longer than target: 0
        MOVE.W  D7,D2
        SUB.W   D6,D2           ; last possible offset (unsigned:
                                ; signed broke past 32767)
        MOVE.W  D3,D1
        SUBQ.W  #1,D1           ; current offset (0-based)
        MOVEA.L A0,A3           ; target cursor
        ADDA.W  D1,A3
RVM_INSOL CMP.W D2,D1
        BHI.S     RVM_INSD        ; past the last offset: 0
        MOVEA.L A3,A0           ; inner cursors (A0 is dead as
        MOVEA.L A1,A2           ; the base once A3 holds it)
        MOVE.W  D6,D5           ; seek bytes left
RVM_INSIL TST.W D5
        BEQ.S     RVM_INSH        ; all seek bytes matched
        MOVE.B  (A0)+,D3        ; (D3 is dead once the empty-
        CMP.B   (A2)+,D3        ; seek check above has passed)
        BNE.S     RVM_INSNX
        SUBQ.W  #1,D5
        BRA     RVM_INSIL
RVM_INSNX ADDQ.W #1,D1
        ADDQ.L  #1,A3
        BRA     RVM_INSOL
RVM_INSH MOVE.W D1,D4
        ADDQ.W  #1,D4           ; result = offset + 1
        BRA.S     RVM_INSD
RVM_INSH0 MOVE.W D3,D4          ; empty seek: result = start
RVM_INSD MOVEA.L (SP)+,A2       ; the result entry back
        MOVEA.L (SP)+,A3        ; the VM PC back
        MOVE.L  D4,8(A2)        ; result over the first entry
        MOVE.B  #1,15(A2)       ; INT tag
        LEA     16(A2),A4
        BRA     RVM_NEXT

; --- SPACE$ (R2.6 batch 5): FN 23 = (count) -> string ----
; Mirrors the interpreter's FE_SPC: a negative count is
; ?FC, over 65535 is ?LS (R2.12).  The fill is ALLOC'd
; like CHR$.
RVM_FN_SPACE SUBA.W #16,A4
        MOVE.L  8(A4),D3        ; the count (INT entry)
        MOVE.B  #$20,D7         ; fill byte: space
        BRA.S     RVM_SPCHK

; --- STRING$ (2026-12-07): FN 33.  Two INT entries: count
; at A4, code at 16(A4) (the compilers turn a string second
; argument into ASC first).  Negative code is ?FC; the low
; byte fills.  Shares the SPACE$ checks + fill tail. -----
RVM_FN_STRG SUBA.W #32,A4
        MOVE.L  24(A4),D7       ; the code (INT entry at +16)
        TST.L   D7
        BMI     FCERR
        MOVE.L  8(A4),D3        ; the count (INT entry)
RVM_SPCHK TST.L D3
        BMI     FCERR
        CMPI.L  #65535,D3
        BHI     LSERR
RVM_SPFILL MOVE.L D3,-(SP)     ; GC inside ALLOC clobbers D0-D3
        MOVE.W  D3,D0           ; length
        LEA     8(A4),A1        ; owner = inline descriptor
        BSR     RVM_ALLOC       ; A0 = data
        MOVE.L  (SP)+,D3
        MOVEA.L A0,A1
        MOVE.W  D3,D0
        BEQ.S     RVM_SPFB        ; zero: nothing to fill
RVM_SPFL MOVE.B D7,(A1)+
        SUBQ.W  #1,D0
        BNE     RVM_SPFL
RVM_SPFB MOVE.L A0,8(A4)        ; descriptor: data pointer
        MOVE.W  D3,D0           ; descriptor: length word
        ROR.W   #8,D0
        MOVE.W  D0,12(A4)
        CLR.B   14(A4)          ; pad
        LEA     8(A4),A0
        MOVE.L  A0,(A4)         ; descriptor self-pointer
        MOVE.B  #2,15(A4)       ; string tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

; --- STR$ (R2.6 chunk 2): FN 24.  The argument keeps its
; natural entry tag (the compilers emit it unconverted): an
; INT entry goes through SFLOAT32, an FP entry through
; LD_FAC, and FOUT produces exactly the interpreter's STR$
; text in FBUFF (PRINT's trailing space is RVM_PRTF's own
; addition, not FOUT's).  The text is copied into a fresh
; arena string, like CHR$ / SPACE$.
RVM_FN_STR SUBA.W #16,A4        ; A4 = the argument entry
        TST.B   15(A4)          ; INT entry?
        BNE.S     RVM_ST_I
        MOVEA.L A4,A0
        BSR     RVM_E2FAC       ; FP entry image -> FAC
        BRA.S     RVM_ST_F
RVM_ST_I MOVE.L 8(A4),D0
        BSR     SFLOAT32        ; INT -> FAC (exact here)
RVM_ST_F BSR     FOUT           ; FBUFF = the text
        LEA     FBUFF(A5),A0
        MOVEQ   #0,D3
RVM_ST_M TST.B   (A0)+          ; measure to the NUL
        BEQ.S     RVM_ST_A
        ADDQ.W  #1,D3
        BRA     RVM_ST_M
RVM_ST_A MOVE.L  D3,-(SP)       ; GC inside ALLOC clobbers D0-D3
        MOVE.W  D3,D0           ; length
        LEA     8(A4),A1        ; owner = inline descriptor
        BSR     RVM_ALLOC       ; A0 = data
        MOVE.L  (SP)+,D3
        LEA     FBUFF(A5),A1
        MOVEA.L A0,A2
        MOVE.W  D3,D0
        BEQ.S     RVM_ST_D        ; zero: nothing to copy
RVM_ST_C MOVE.B  (A1)+,(A2)+
        SUBQ.W  #1,D0
        BNE     RVM_ST_C
RVM_ST_D MOVE.L  A0,8(A4)       ; descriptor: data pointer
        MOVE.B  D3,12(A4)       ; descriptor: length word
        CLR.B   13(A4)          ; high byte (byte stores:
        CLR.B   14(A4)          ; pad; a word at +13 is odd)
        LEA     8(A4),A0
        MOVE.L  A0,(A4)         ; descriptor self-pointer
        MOVE.B  #2,15(A4)       ; string tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

; --- VARPTR (R2.6 chunk 2): op 60.  Operands: slot byte,
; mode byte.  Mode 0 = FP / string scalar: the result is
; the slot's own address (the FP value sits at +0, and for
; a string variable the slot IS its descriptor: data
; pointer at +0, length word at +4/+5, exactly the
; interpreter's layout).  Mode 1 = % scalar: the INT field
; sits at slot +8 (the value-stack entry layout), so the
; result is slot +8 -- LEEK(VARPTR(A%)) reads the value
; back, as on the interpreter.  Mode 4 / 8 = array element
; of that stride (R2.12 MBC2: the 6-byte element form is
; gone with MBC1): pop the index entry and add the array
; base (slot +8, stored by DIMARR).  The result is an INT
; entry holding the address of the value field / element
; descriptor.
RVM_VARPTR BSR  RVM_SLOT        ; A0 = slot
        MOVEQ   #0,D2
        MOVE.B  (A3)+,D2        ; mode byte
        CMPI.B  #1,D2
        BEQ.S     RVM_VP_I
        TST.W   D2
        BEQ.S     RVM_VP_S
        SUBA.W  #16,A4          ; A4 = the index entry
        MOVE.L  8(A4),D0        ; the index
        MOVE.L  8(A0),A1        ; array base
        ADD.L   D0,D0           ; 2x
        CMPI.B  #4,D2
        BEQ.S     RVM_VP_4
        ADD.L   D0,D0           ; 4x
RVM_VP_4 ADD.L   D0,D0          ; 4x / 8x
RVM_VP_D ADDA.L  D0,A1
        MOVE.L  A1,8(A4)
        BRA.S     RVM_VP_T
RVM_VP_S MOVE.L  A0,8(A4)
        BRA.S     RVM_VP_T
RVM_VP_I LEA     8(A0),A1
        MOVE.L  A1,8(A4)
RVM_VP_T MOVE.B  #1,15(A4)      ; INT tag
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_FN_LEN SUBA.W #16,A4
        MOVEA.L (A4),A0
        MOVEQ   #0,D0
        MOVE.W  4(A0),D0        ; length word
        ROR.W   #8,D0
        MOVE.L  D0,8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_FN_ASC SUBA.W #16,A4
        MOVEA.L (A4),A0
        TST.W   4(A0)           ; length word (either byte)
        BEQ     IQERR           ; ASC(""): ?IQ, as the
                                ; interpreter rules (was a
                                ; silent RVM_END; STRING$
                                ; parity find, 2026-12-07)
        MOVEA.L (A0),A0
        MOVEQ   #0,D0
        MOVE.B  (A0),D0
        MOVE.L  D0,8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_FN_CHR SUBA.W #16,A4
        MOVE.L  8(A4),D3        ; the byte value
        MOVE.L  D3,-(SP)        ; GC inside ALLOC clobbers D0-D3:
        MOVE.W  #1,D0           ; the byte rides the CPU stack
        LEA     8(A4),A1        ; owner = inline descriptor
        BSR     RVM_ALLOC
        MOVE.L  (SP)+,D3
        MOVE.B  D3,(A0)
        MOVE.L  A0,8(A4)
        MOVE.B  #1,12(A4)       ; length word = 1
        CLR.B   13(A4)          ; high byte (byte stores:
        CLR.B   14(A4)          ; pad; a word at +13 is odd)
        LEA     8(A4),A0
        MOVE.L  A0,(A4)
        MOVE.B  #2,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_FN_VAL SUBA.W #16,A4
        MOVEA.L (A4),A0         ; descriptor
        MOVEQ   #0,D2
        MOVE.W  4(A0),D2        ; length word
        ROR.W   #8,D2
        MOVEA.L (A0),A1         ; data
        TST.W   D2
        BNE.S     RVM_VL_GO
        CLR.L   (A4)            ; VAL("") = 0 (FAC image)
        CLR.L   4(A4)
        CLR.B   15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)
RVM_VL_GO MOVE.L A6,-(SP)       ; VALFN's plant-a-terminator,
        MOVEA.L A1,A0           ; verbatim in shape
        MOVEQ   #0,D0
        MOVE.W  D2,D0
        ADDA.L  D0,A0
        MOVE.L  A0,-(SP)
        MOVEQ   #0,D0
        MOVE.B  (A0),D0
        MOVE.L  D0,-(SP)
        CLR.B   (A0)
        MOVEA.L A1,A6
        SUBQ.L  #1,A6
        BSR     CHRGET
        BSR     INPFIN
        MOVE.L  (SP)+,D0
        MOVEA.L (SP)+,A0
        MOVE.B  D0,(A0)
        MOVEA.L (SP)+,A6
        BRA     RVM_PUSHFAC     ; FP entry; PUSHFAC materialises
                                ; a lazy INT result's shadow

; (RVM_FN_INT moved to 71-rvm-hi.asm 2026-12-07: the
; CTRL-C-in-INPUT fix grew the shared core 6 bytes past
; $7000; its only caller is the CALLFN table.)

RVM_FN_ABS SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     FABSFN
        BRA     RVM_PUSHFAC

; RVM_FN_PEEK/DEEK/LEEK moved to 71-rvm-hi.asm
; 2026-12-07 (main-runtime headroom; FNTAB DC.L
; dispatch makes the move placement-only).  DEEK
; followed once STRING$ filled main to $7000 and
; hi micro-shrinks freed the room.
RVM_FN_USR SUBA.W #16,A4
        TST.B   15(A4)
        BNE.S     RVM_US_I
        MOVEA.L A4,A0
        BSR     RVM_E2FAC       ; VALTYP := 0 (FP argument)
        BRA.S     RVM_US_C
RVM_US_I MOVE.L 8(A4),D0
        BSR     SFLOAT32        ; VALTYP=1, FACINT=value
RVM_US_C BSR    USRFN          ; translates at the ABI boundary
        TST.B   VALTYP(A5)
        BNE.S     RVM_US_RI
        BRA     RVM_PUSHFAC     ; FP result: image entry + NEXT
RVM_US_RI MOVE.L FACINT(A5),8(A4)
        MOVE.B  #1,15(A4)
RVM_US_D ADDA.W #16,A4
        BRA     RVM_NEXT

; (RVM_FN_FRE moved to 71-rvm-hi.asm 2026-12-07: the
; ELSE end-check fixes grew the shared core past $7000
; again; its only caller is the CALLFN table.)

; (RVM_FN_SUB moved to 71-rvm-hi.asm in R2.7 Batch A3:
; the label-hash batch grew the core past $7000 again;
; its only callers are the hi-area substring tails.)

; (RVM_FN_LEFT / RVM_FN_RIGHT / RVM_FN_MID2 / RVM_FN_MID3
; moved to 71-rvm-hi.asm in R2.7 Batch A1: the main
; runtime must end below the kernel-home window.)

; (RVM_FN_FRE lives at the 71-rvm-hi.asm tail since the
; R1 FAC-image batch 2026-12-17: the image helpers grew
; main past the kernel window and the shared-tail folding
; freed the hi room; its only caller is the CALLFN table.)

RVM_FN_SGN SUBA.W #16,A4        ; 32 SGN (2026-12-07; moved
                                ; back to main R2.12: the MBC2
                                ; word-length growth overflowed
                                ; hi, main had the room)
        TST.B   15(A4)
        BNE.S     RVM_FS_I        ; INT entry
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        TST.B   FAC+4(A5)             ; exponent 0 = zero
        BEQ.S     RVM_FS_Z
        MOVEQ   #1,D0
        TST.B   FACSIGN(A5)         ; sign bit (FAC+1 top is the hidden bit)
        BPL.S     RVM_FS_P
        MOVEQ   #-1,D0
        BRA.S     RVM_FS_P
RVM_FS_I MOVE.L 8(A4),D0
        BEQ.S     RVM_FS_Z
        BMI.S     RVM_FS_N
        MOVEQ   #1,D0
        BRA.S     RVM_FS_P
RVM_FS_N MOVEQ  #-1,D0
        BRA.S     RVM_FS_P
RVM_FS_Z MOVEQ  #0,D0
RVM_FS_P BSR    SFLOAT32        ; FAC := -1/0/1 as FP
        BRA     RVM_PUSHFAC

RVM_FN_INT SUBA.W #16,A4        ; (hi 2026-12-07, back to
        MOVEA.L A4,A0           ; main R2.12, see FN_SGN)
        BSR     RVM_E2FAC
        BSR     INTFN
        BRA     RVM_PUSHFAC

