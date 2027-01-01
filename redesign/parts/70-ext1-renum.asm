; RENUM part -- RENUMH and its helpers, split out of
; 70-ext1-direct.asm 2026-12-07 so the rd-c flavour can
; place the block at $7200 (70d-renum-org.asm): RENUM is
; direct-mode-only cold code reached through FT_RENUM's
; LEA RENUMH(PC),A0, and moving its 940 B out of the main
; flow buys rd-c main headroom (290 -> ~1230 B) with no
; semantic change.  Sim flavours keep it inline right
; after 70-ext1-direct.asm.  The rvm flavour never
; includes this part (70-ext1-vstub.asm stubs RENUMH).
; Do not assemble on its own.
;
;---------------------------------------------------------------------
; RENUMH -- RENUM [new][,old][,inc] (R2.6 renum batch; N88/Hu
; form, interpreter only -- the declared editor-class exception
; to R3 parity).  Defaults 10 / first line / 10.  Lines with a
; number >= old are renumbered from new by inc; earlier lines
; keep their numbers.  R2.6 closing: old may be a *LABEL,
; meaning the label's defining line (RN_LBL).  References after GOTO / GOSUB / RUN /
; THEN / ELSE and in ON lists are rewritten through the map;
; references to kept or nonexistent lines stay as they are,
; and *LABEL references (names) are never touched.  Every
; check runs before a single byte changes: a bad argument,
; an increment of 0, a new number over 63999 or out of order,
; a collision with a kept line, or more than RENCAP renumbered
; lines is ?FC with the program untouched.  Exits through
; READY (execution state does not survive a renumber).  When
; a rewrite actually shifted the text, the variables are
; cleared on exit (CLEARC): their entries sit past VARTAB,
; do not move with the text, and would otherwise be stranded
; with ARYTAB/STREND pointing into the end marker.
;
; The map lives in GCLIST (RENCAP x {old,new}); RENUMH makes no
; string allocation, so no GC can run while it works.  The
; per-line rewrite buffer is LBLTAB (2 KB; a tokenized body
; is bounded by the input buffer plus reference growth).
; On exit the line table is rebuilt (RN_BDONE) and the label
; table invalidated, to be rebuilt by RUNC.
;---------------------------------------------------------------------
RENUMH  MOVE.W  #10,RENNEW(A5)
        MOVE.W  #0,RENOLD(A5)
        MOVE.W  #10,RENNINC(A5)
        CLR.W   RENMOV(A5)
        BSR.S     RN_ISDIG
        BNE.S     RN_P1
        BSR     LINGET
        MOVE.W  LINNUM(A5),RENNEW(A5)
RN_P1   CMPI.B  #$2C,D0
        BNE.S     RN_PD
        BSR     CHRGET
        CMPI.B  #$2A,D0         ; R2.6 closing: '*' here is a
        BEQ.S   RN_LBL            ; label boundary, not a number
        BSR.S     RN_ISDIG
        BNE.S     RN_P2
        BSR     LINGET
        MOVE.W  LINNUM(A5),RENOLD(A5)
RN_P2   CMPI.B  #$2C,D0
        BNE.S     RN_PD
        BSR     CHRGET
        BSR.S     RN_ISDIG
        BNE.S     RN_PD
        BSR     LINGET
        MOVE.W  LINNUM(A5),RENNINC(A5)
RN_PD   TST.B   D0
        BEQ.S     RN_POK
        CMPI.B  #$3A,D0
        BEQ.S     RN_POK
        CMPI.B  #ELSEK,D0
        BNE     SNERR
RN_POK  TST.W   RENNINC(A5)
        BEQ     FCERR
        BSR.S     RN_PH_A
        TST.W   RENNCT(A5)
        BEQ     READY           ; nothing to renumber: done
        BRA     RN_PH_B

; RN_LBL -- the old argument given as *LABEL (R2.6 closing):
; LBLRES consumes the reference and resolves it -- an
; undefined label is USERR, the label semantics everywhere
; else -- and RENOLD becomes the defining line's number.
; The parse continues on the terminator after the name,
; exactly as after LINGET.  (The cruncher's reference zone
; keeps the name verbatim, keyword spellings included.)
RN_LBL  BSR     LBLRES
        MOVE.W  LINNUM(A5),RENOLD(A5)
        BRA     RN_P2

; RN_ISDIG -- Z=1 iff D0.B is '0'..'9'.  Clobbers D2.
RN_ISDIG MOVE.B D0,D2
        SUBI.B  #$30,D2
        CMPI.B  #9,D2
        BHI.S     RN_IDN
        MOVEQ   #0,D2
        RTS
RN_IDN  MOVEQ   #1,D2
        RTS

;---------------------------------------------------------------------
; Phase A -- walk the program once, build the (old,new) map
; in GCLIST and validate the whole renumber.  Read-only.
; D7 = running new number, D3 = previous new (order check),
; D4 = last kept line number (-1 while none seen).
;---------------------------------------------------------------------
RN_PH_A MOVEA.L TXTTAB(A5),A0
        LEA     GCLIST,A1
        MOVE.W  RENNEW(A5),D7
        MOVEQ   #0,D3
        MOVEQ   #-1,D4
        CLR.W   RENNCT(A5)
RN_AL   TST.L   (A0)
        BEQ.S     RN_ARTS         ; end marker: done
        MOVE.W  4(A0),D0
        CMP.W   RENOLD(A5),D0
        BCS.S     RN_KEPT
        CMPI.W  #63999,D7
        BHI     FCERR           ; new number out of range
        CMP.W   D3,D7
        BCS     FCERR           ; wrapped / out of order
        TST.W   RENNCT(A5)
        BNE.S     RN_ANF
        CMPI.L  #-1,D4
        BEQ.S     RN_ANF
        CMP.W   D4,D7
        BLS     FCERR           ; first new <= last kept
RN_ANF  CMPI.W  #RENCAP,RENNCT(A5)
        BCC     FCERR           ; map capacity
        MOVE.W  D0,(A1)+
        MOVE.W  D7,(A1)+
        ADDQ.W  #1,RENNCT(A5)
        MOVE.W  D7,D3
        ADD.W   RENNINC(A5),D7
        MOVEA.L (A0),A0
        BRA     RN_AL
RN_KEPT MOVE.W  D0,D4
        MOVEA.L (A0),A0
        BRA     RN_AL
RN_ARTS RTS

;---------------------------------------------------------------------
; Phase B -- rewrite line by line.  Each body is scanned into
; the LBLTAB buffer with its references rewritten; if the
; length changed, the tail of the program (to VARTAB) shifts
; by the delta and every link from this line on is adjusted.
; D7 = next header number for a renumbered line.
;
; SLOT RULE (hardware fix, 2026-11-29): a stored body occupies
; an even number of bytes -- the line-entry code pads an
; odd-length body with one byte after its NUL, so every line
; head is even-aligned.  RN_SCAN's lengths exclude that pad,
; so phase B rounds both lengths up to their slot sizes and
; shifts by the (always even) slot delta; an odd-length new
; body gets its pad byte written after the copy.  Shifting by
; an odd delta instead lands the following lines on odd
; addresses: the sim tolerates the odd word/long accesses,
; a real 68000 takes an address error and halts.
;---------------------------------------------------------------------
RN_PH_B MOVEA.L TXTTAB(A5),A0
        MOVE.W  RENNEW(A5),D7
RN_BL   TST.L   (A0)
        BEQ.S     RN_BDONE
        MOVE.W  4(A0),D0
        MOVE.W  D0,RENHDR(A5)
        CMP.W   RENOLD(A5),D0
        BCS.S     RN_BSC
        MOVE.W  D7,RENHDR(A5)
        ADD.W   RENNINC(A5),D7
RN_BSC  LEA     6(A0),A3
        LEA     LBLTAB,A4
        BSR     RN_SCAN         ; D3 = new len, D2 = old len
        MOVE.W  RENHDR(A5),D0
        MOVE.W  D0,4(A0)
        MOVE.W  D2,D0           ; old slot: length rounded
        ADDQ.W  #1,D0           ; up to even (the stored
        ANDI.W  #$FFFE,D0       ; pad is not scanned)
        MOVE.W  D0,D2
        MOVE.W  D3,D0           ; new slot, likewise
        ADDQ.W  #1,D0
        ANDI.W  #$FFFE,D0
        SUB.W   D2,D0           ; slot delta: always even
        BEQ.S     RN_BCP
        MOVE.W  D0,D1
        EXT.L   D1
        BSR.S     RN_SHIFT        ; takes D2 = old slot length
RN_BCP  LEA     LBLTAB,A1
        LEA     6(A0),A2
        MOVE.W  D3,D0
RN_CPL  MOVE.B  (A1)+,(A2)+
        SUBQ.W  #1,D0
        BNE     RN_CPL
        BTST    #0,D3           ; odd new length: write the
        BEQ.S     RN_BNX          ; pad byte after its NUL
        MOVE.B  #0,(A2)
RN_BNX  MOVEA.L (A0),A0
        BRA     RN_BL
RN_BDONE BSR    LT_BUILD        ; R2.10: numbers (and maybe
                                ; addresses) changed -- rebuild
                                ; the line table now; the sparse
                                ; step always builds, so no
                                ; invalid state remains for the
                                ; next STORE/GOTO/EDIT.  Before
                                ; the CLEARC below is fine:
                                ; CLEARC moves no text and does
                                ; not touch the table.  Clobbers
                                ; A0/A1/D0, all dead here.
        CLR.B   LBLVALID(A5)    ; labels keep their scan fallback
        TST.W   RENMOV(A5)          ; if the text moved, the
        BEQ     READY           ; variable entries (which live
        BSR     CLEARC          ; past VARTAB and did not move
        BRA     READY           ; with it) are stranded: clear
                                ; them, so the pointers agree

;---------------------------------------------------------------------
; RN_SHIFT -- move the tail [line end, VARTAB) by D1.L bytes
; (signed, nonzero, even) and add D1 to every link from A0's
; line onward.  In: A0 = line, D2.W = its old body SLOT
; length (the scanned length rounded up to even).
; Clobbers A1, A2, D0.  VARTAB is updated.
;---------------------------------------------------------------------
RN_SHIFT MOVE.W #1,RENMOV(A5)       ; the text moves: variables
                                ; cannot survive (see RN_BDONE)
        LEA     6(A0),A1
        ADDA.W  D2,A1           ; A1 = first tail byte
        MOVEA.L VARTAB(A5),A2
        MOVE.L  A2,D0
        SUB.L   A1,D0           ; D0 = tail length
        TST.L   D1
        BMI.S     RN_SHF
        ADDA.L  D0,A1           ; grow: copy backwards
        MOVEA.L A1,A2
        ADDA.L  D1,A2
RN_SHGL MOVE.B  -(A1),-(A2)
        SUBQ.L  #1,D0
        BNE     RN_SHGL
        BRA.S     RN_SHL
RN_SHF  MOVEA.L A1,A2           ; shrink: copy forwards
        ADDA.L  D1,A2
RN_SHFL MOVE.B  (A1)+,(A2)+
        SUBQ.L  #1,D0
        BNE     RN_SHFL
RN_SHL  MOVEA.L A0,A2
RN_SHLL MOVE.L  (A2),D0
        BEQ.S     RN_SHD          ; the end marker's zero link
        ADD.L   D1,D0
        MOVE.L  D0,(A2)
        MOVEA.L D0,A2
        BRA     RN_SHLL
RN_SHD  MOVE.L  VARTAB(A5),D0
        ADD.L   D1,D0
        MOVE.L  D0,VARTAB(A5)
        RTS

;---------------------------------------------------------------------
; RN_SCAN -- copy one tokenized body from (A3) to (A4),
; rewriting line references through the map.  The zone rules
; are the cruncher's (batch 4): strings, REM (rest of line),
; DATA (to ':' outside quotes) and label markers/names pass
; through untouched; only the digit runs in a reference zone
; (after GOTO/GOSUB/RUN/THEN/ELSE, ','-continued for ON
; lists) are looked up.  A run not in the map, or longer
; than 5 digits, is copied as it stands.
; Out: D3 = new body length, D2 = old body length (both
; include the terminating NUL).  Clobbers D0, D1, D5, D6, A5.
;---------------------------------------------------------------------
RN_SCAN MOVE.L  A3,-(SP)
        MOVE.L  A4,-(SP)
        MOVEQ   #0,D5           ; state 0: normal
RN_SCL  MOVE.B  (A3),D0
        TST.B   D5
        BEQ.S     RN_S0
        CMPI.B  #1,D5
        BEQ     RN_S1
        CMPI.B  #2,D5
        BEQ     RN_S2
        CMPI.B  #3,D5
        BEQ     RN_S3
        BRA     RN_S4           ; state 4: DATA string
; --- state 0: normal
RN_S0   TST.B   D0
        BEQ     RN_SFIN         ; terminator: copy and finish
        CMPI.B  #$22,D0
        BEQ.S     RN_S0Q
        CMPI.B  #REMTK,D0
        BEQ.S     RN_S0REM
        CMPI.B  #QUOTK,D0       ; ' comment (R2.6 close-2): the
        BEQ.S     RN_S0REM        ; raw-copy state, exactly as REM
        CMPI.B  #DATATK,D0
        BEQ.S     RN_S0DAT
        CMPI.B  #LBLTK,D0
        BEQ.S     RN_S0LBL
        CMPI.B  #GOTOTK,D0
        BEQ.S     RN_S0REF
        CMPI.B  #GOSUBTK,D0
        BEQ.S     RN_S0REF
        CMPI.B  #RUNK,D0
        BEQ.S     RN_S0REF
        CMPI.B  #THENTK,D0
        BEQ.S     RN_S0REF
        CMPI.B  #ELSEK,D0
        BEQ.S     RN_S0REF
        MOVE.B  (A3)+,(A4)+
        BRA     RN_SCL
RN_S0Q  MOVE.B  (A3)+,(A4)+
        MOVEQ   #1,D5
        BRA     RN_SCL
RN_S0REM MOVE.B (A3)+,D0        ; REM: the rest verbatim
        MOVE.B  D0,(A4)+
        TST.B   D0
        BNE     RN_S0REM
        BRA     RN_SDONE
RN_S0DAT MOVE.B (A3)+,(A4)+
        MOVEQ   #2,D5
        BRA     RN_SCL
RN_S0LBL MOVE.B (A3)+,(A4)+     ; label marker: name verbatim
RN_S0LL MOVE.B  (A3),D0
        BSR     CRNALN
        BNE     RN_SCL
        MOVE.B  (A3)+,(A4)+
        BRA     RN_S0LL
RN_S0REF MOVE.B (A3)+,(A4)+
        MOVEQ   #3,D5
        BRA     RN_SCL
; --- state 1: string
RN_S1   MOVE.B  (A3)+,(A4)+
        TST.B   D0
        BEQ     RN_SDONE
        CMPI.B  #$22,D0
        BNE     RN_SCL
        MOVEQ   #0,D5
        BRA     RN_SCL
; --- state 2: DATA
RN_S2   MOVE.B  (A3)+,(A4)+
        TST.B   D0
        BEQ     RN_SDONE
        CMPI.B  #$22,D0
        BEQ.S     RN_S2Q
        CMPI.B  #$3A,D0
        BNE     RN_SCL
        MOVEQ   #0,D5
        BRA     RN_SCL
RN_S2Q  MOVEQ   #4,D5
        BRA     RN_SCL
; --- state 4: DATA string
RN_S4   MOVE.B  (A3)+,(A4)+
        TST.B   D0
        BEQ     RN_SDONE
        CMPI.B  #$22,D0
        BNE     RN_SCL
        MOVEQ   #2,D5
        BRA     RN_SCL
; --- state 3: reference zone
RN_S3   CMPI.B  #$20,D0
        BEQ.S     RN_S3SP
        CMPI.B  #$2A,D0         ; '*': a label reference
        BEQ.S     RN_S3LB
        BSR     RN_ISDIG
        BEQ.S     RN_S3NUM
        MOVEQ   #0,D5           ; anything else: not a
        BRA     RN_SCL          ; reference after all;
                                ; reprocess in state 0
RN_S3SP MOVE.B  (A3)+,(A4)+
        BRA     RN_SCL
RN_S3LB MOVE.B  (A3)+,(A4)+
RN_S3LL MOVE.B  (A3),D0
        BSR     CRNALN
        BNE.S     RN_S3SEP
        MOVE.B  (A3)+,(A4)+
        BRA     RN_S3LL
RN_S3NUM MOVEA.L A3,A2          ; digit run: [A5, A3)
        MOVEQ   #0,D6
RN_S3NL MOVE.B  (A3),D0
        BSR     RN_ISDIG
        BNE.S     RN_S3ND
        MOVEQ   #0,D2
        MOVE.B  D0,D2
        SUBI.B  #$30,D2
        MULU.W  #10,D6
        ADD.L   D2,D6
        ADDQ.L  #1,A3
        BRA     RN_S3NL
RN_S3ND MOVE.L  A3,D1           ; run longer than 5 digits
        SUB.L   A2,D1           ; cannot be a line number
        CMPI.L  #5,D1
        BHI.S     RN_S3CP
        LEA     GCLIST,A1
        MOVE.W  RENNCT(A5),D1
RN_S3LK MOVE.W  (A1)+,D2
        MOVE.W  (A1)+,D0
        CMP.W   D6,D2
        BEQ.S     RN_S3FND
        SUBQ.W  #1,D1
        BNE     RN_S3LK
        BRA.S     RN_S3CP         ; not in the map: as-is
RN_S3FND MOVE.W D0,D1           ; the new number
        BSR.S     RN_EMIT
        BRA.S     RN_S3SEP
RN_S3CP MOVEA.L A2,A1
RN_S3CL CMP.L   A3,A1
        BCC.S     RN_S3SEP
        MOVE.B  (A1)+,(A4)+
        BRA     RN_S3CL
RN_S3SEP CMPI.B #$2C,(A3)        ; ON list: another follows
        BNE.S     RN_S3OUT
        MOVE.B  (A3)+,(A4)+
        BRA     RN_SCL          ; still state 3
RN_S3OUT MOVEQ  #0,D5
        BRA     RN_SCL
RN_SFIN MOVE.B  (A3)+,(A4)+     ; the terminating NUL
RN_SDONE MOVE.L (SP)+,D1
        MOVE.L  A4,D3
        SUB.L   D1,D3
        MOVE.L  (SP)+,D1
        MOVE.L  A3,D2
        SUB.L   D1,D2
        RTS

;---------------------------------------------------------------------
; RN_EMIT -- write D1.W (0..63999) as decimal at (A4)+.
; Clobbers D0, D1, D2, D6, A1.
;---------------------------------------------------------------------
RN_EMIT LEA     RN_POW(PC),A1
        MOVEQ   #0,D6           ; digits started flag
RN_EML  MOVE.W  (A1)+,D0
        BEQ.S     RN_EMD
        MOVE.L  D1,D2
        DIVU.W  D0,D2           ; quot (low) / rem (high)
        TST.W   D2
        BNE.S     RN_EM1
        TST.W   D6
        BNE.S     RN_EM1
        CMPI.W  #1,D0
        BEQ.S     RN_EM1          ; the units digit always prints
        BRA     RN_EML          ; leading zero: D1 unchanged
RN_EM1  MOVEQ   #1,D6
        MOVE.B  D2,D0
        ADDI.B  #$30,D0
        MOVE.B  D0,(A4)+
        SWAP    D2
        MOVE.W  D2,D1
        BRA     RN_EML
RN_EMD  RTS
        EVEN
RN_POW  DC.W    10000,1000,100,10,1,0

