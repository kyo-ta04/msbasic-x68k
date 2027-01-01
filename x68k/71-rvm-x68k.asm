; RVM.X loader / exit funnel (stage 3a) -- replaces the
; flagship RVM_BOOT..RVM_EXIT section of 71-rvm.asm in
; the generated source (build_x68k.py transform).  The
; unit comes from the command line (RVM.X name.UNT; -s/-i
; wrapper flags are skipped), is read whole into the
; 96KB RVM_CODE arena, and verified exactly as the
; flagship tape loader verifies (magic, declared length,
; BSD-sum trailer, header offsets, nvars cap) before
; the VM starts.  No RUN wait, no shell window: exits go
; through DOS _EXIT2 with the flagship STAT codes
; (0 = END, 1 = load failure, 2 = abnormal stop).
; D7 = file length (payload + 2 trailer), D6 = payload
; length, D5 = BSD sum, D2.B = failure reason char.
        EVEN
RVM_BOOT BSR    FCINIT          ; channels start closed
        MOVE.B  #'F',D2         ; failure reason: file/name
        MOVEA.L X68CMDPTR,A0    ; command-line text
        MOVE.L  X68CMDLEN,D1
        LEA     X68NAME,A1
        MOVEQ   #0,D2           ; name length
RVM_ARG1 TST.L  D1              ; skip spaces and -s/-i flags
        BEQ     RVM_LD_BAD      ; no unit name (D2='F' preset)
        MOVE.B  (A0),D0
        CMPI.B  #$20,D0
        BNE     RVM_ARG2
        ADDQ.L  #1,A0
        SUBQ.L  #1,D1
        BRA     RVM_ARG1
RVM_ARG2 CMPI.B #$2D,D0         ; '-': a wrapper flag, skip token
        BNE     RVM_ARG4
RVM_ARG3 TST.L  D1
        BEQ     RVM_LD_BAD
        MOVE.B  (A0)+,D0
        SUBQ.L  #1,D1
        CMPI.B  #$20,D0
        BNE     RVM_ARG3
        BRA     RVM_ARG1
RVM_ARG4 TST.L  D1              ; copy the unit name
        BEQ     RVM_ARG5
        MOVE.B  (A0)+,D0
        SUBQ.L  #1,D1
        CMPI.B  #$20,D0
        BEQ     RVM_ARG5
        CMPI.W  #127,D2
        BCC     RVM_LD_BAD      ; name too long
        MOVE.B  D0,(A1)+
        ADDQ.W  #1,D2
        BRA     RVM_ARG4
RVM_ARG5 CLR.B  (A1)
        TST.W   D2
        BEQ     RVM_LD_BAD
; Stage3c (C): remaining tokens queue as INPUT lines
; (token + CR each), so RVM.X BXCOMP.UNT SRC.BAS OUT.UNT
; compiles in one line.  Overflow truncates silently.
        LEA     X68ARGQ,A1
        MOVEQ   #0,D2           ; queue length
RVM_Q1  TST.L   D1              ; skip spaces
        BEQ     RVM_Q5
        MOVE.B  (A0),D0
        CMPI.B  #$20,D0
        BNE     RVM_Q2
        ADDQ.L  #1,A0
        SUBQ.L  #1,D1
        BRA     RVM_Q1
RVM_Q2  TST.L   D1              ; copy one token
        BEQ     RVM_Q4
        MOVE.B  (A0)+,D0
        SUBQ.L  #1,D1
        CMPI.B  #$20,D0
        BEQ     RVM_Q4
        CMPI.W  #510,D2
        BCC     RVM_Q2          ; full: swallow the rest
        MOVE.B  D0,(A1)+
        ADDQ.W  #1,D2
        BRA     RVM_Q2
RVM_Q4  CMPI.W  #511,D2
        BCC     RVM_Q5
        MOVE.B  #$0D,(A1)+      ; line terminator for INPUT
        ADDQ.W  #1,D2
        BRA     RVM_Q1
RVM_Q5  MOVE.W  D2,X68ARGQL+2   ; length (long, high word 0)
        CLR.L   X68ARGQP
        CLR.W   -(SP)           ; _OPEN read
        PEA     X68NAME
        DC.W    $FF3D
        ADDQ.L  #6,SP
        TST.L   D0
        BPL     RVM_OP_OK
        MOVE.B  #'F',D2         ; no such file (D2 was the
        BRA     RVM_LD_BAD      ; name length until here)
RVM_OP_OK
        MOVE.W  D0,X68FH
        LEA     RVM_CODE,A2     ; read the whole file in
        MOVEQ   #0,D7           ; total bytes
RVM_RD1 MOVE.L  #98304,D0
        SUB.L   D7,D0           ; arena space left
        BEQ     RVM_RD2         ; full: one more read decides
        MOVE.L  D0,-(SP)
        MOVE.L  A2,-(SP)
        MOVE.W  X68FH,-(SP)
        DC.W    $FF3F           ; _READ
        LEA     10(SP),SP
        TST.L   D0
        BMI     RVM_LD_BADF
        BEQ     RVM_RD3         ; EOF: D7 = file length
        ADDA.L  D0,A2
        ADD.L   D0,D7
        BRA     RVM_RD1
RVM_RD2 MOVE.L  #1,-(SP)        ; arena full: any byte left
        PEA     X68NAME         ; means the unit is too big
        MOVE.W  X68FH,-(SP)
        DC.W    $FF3F
        LEA     10(SP),SP
        TST.L   D0
        BGT     RVM_LD_BADF      ; too big (reason A below)
RVM_RD3 MOVE.W  X68FH,-(SP)
        DC.W    $FF3E           ; _CLOSE
        ADDQ.L  #2,SP
RVM_VERIFY MOVE.B #'T',D2
        CMPI.L  #36,D7
        BCS     RVM_LD_BAD      ; too short for header + END +
                                ; trailer
        MOVE.L  D7,D6
        SUBQ.L  #2,D6           ; D6 = payload length
        LEA     RVM_CODE,A2
        MOVEQ   #0,D5           ; BSD sum over the payload
        MOVE.L  D6,D4
RVM_SUM MOVE.B  (A2)+,D0
        ROR.W   #1,D5
        ADD.W   D0,D5
        SUBQ.L  #1,D4
        BNE     RVM_SUM
        MOVE.B  #'S',D2
        MOVE.B  (A2)+,D3        ; trailer: stored BSD sum
        LSL.W   #8,D3
        MOVE.B  (A2),D3
        CMP.W   D5,D3
        BNE     RVM_LD_BAD
        MOVE.W  D3,D0           ; fold the trailer in: D5 =
        LSR.W   #8,D0           ; whole-file sum (UNIT line)
        ROR.W   #1,D5
        ADD.W   D0,D5
        ROR.W   #1,D5
        MOVEQ   #0,D0
        MOVE.B  D3,D0
        ADD.W   D0,D5
        MOVE.B  #'M',D2
        LEA     RVM_CODE,A2     ; unit base
        CMPI.W  #$4D42,(A2)     ; 'MB'
        BNE     RVM_LD_BAD
        CMPI.W  #$4332,2(A2)    ; 'C2' (R2.12 MBC2; MBC1 rejected)
        BNE     RVM_LD_BAD
        MOVE.B  #'L',D2
        MOVE.L  8(A2),D0        ; declared total length
        CMP.L   D6,D0
        BNE     RVM_LD_BAD
        MOVEQ   #16,D1          ; header offsets inside the
        BSR     RVM_CHKOFF      ; payload, DATA offset even,
        MOVEQ   #18,D1          ; nvars capped (flagship
        BSR     RVM_CHKOFF      ; loader checks, verbatim)
        MOVEQ   #26,D1
        BSR     RVM_CHKOFF
        MOVEQ   #22,D1
        BSR     RVM_CHKOFF
        BTST    #0,D0           ; D0 = DATA offset
        BNE     RVM_LD_BAD
        MOVE.W  12(A2),D0       ; nvars
        CMPI.W  #1184,D0
        BHI     RVM_LD_BAD
        MOVEQ   #16,D1          ; FP pool base
        LEA     VMCTL+24,A1
        BSR     RVM_SETCELL
        MOVEQ   #18,D1          ; string pool base
        LEA     4(A1),A1
        BSR     RVM_SETCELL
        MOVEQ   #22,D1          ; DATA pool pointer
        LEA     -16(A1),A1
        BSR     RVM_SETCELL
        MOVE.L  A0,VMCTL+16     ; DATA base (RESTORE target)
        MOVEQ   #26,D1          ; code base
        LEA     20(A1),A1
        BSR     RVM_SETCELL
        MOVE.L  A0,VMCTL+20     ; DATA end = code base
        MOVEA.L A0,A3           ; VM PC = code base (R2.9: A3, A5=ZP)
        MOVE.W  12(A2),D0       ; clear the variable slots
        LSL.W   #4,D0
        LEA     VMVARS,A0
        TST.W   D0
        BEQ     RVM_BC_D
RVM_BC  CLR.B   (A0)+
        SUBQ.W  #1,D0
        BNE     RVM_BC
RVM_BC_D LEA    VMVSTK,A4
        MOVE.L  #VMFORST,RVMFORP
        MOVE.L  #ARENAB,VMCTL+4
        MOVE.L  #ARENAE,VMCTL+8
        MOVE.L  #UVSTK,VMCTL+36
        MOVE.L  #UVPOOL,VMCTL+40
        TST.B   X68VERB         ; silent unless -v
        BEQ     RVM_QUIET
        BSR     RVM_UNITPR      ; "RVM UNIT <size>/<sum>"
RVM_QUIET
        BRA     RVM_NEXT

; RVM_CHKOFF / RVM_SETCELL -- flagship loader helpers,
; verbatim (71-rvm.asm).
RVM_CHKOFF MOVEQ #0,D0
        MOVE.W  (A2,D1.W),D0
        CMP.L   D6,D0
        BCC     RVM_LD_BAD
        RTS
RVM_SETCELL MOVEQ #0,D0
        MOVE.W  (A2,D1.W),D0
        MOVEA.L A2,A0
        ADDA.L  D0,A0
        MOVE.L  A0,(A1)
        RTS

; RVM_UNITPR -- "RVM UNIT <size>/<sum>" (flagship form,
; no VERBOSE tail echo on DOS).
RVM_UNITPR LEA  RVM_UNITXT(PC),A0
        BSR     STROUT
        MOVE.L  D7,D0
        BSR     PRTDEC
        MOVE.B  #'/',D0
        BSR     MONCOUT
        MOVEQ   #3,D2
RVM_UH  ROL.W   #4,D5
        MOVE.B  D5,D0
        ANDI.B  #$0F,D0
        ADDI.B  #'0',D0
        CMPI.B  #'9'+1,D0
        BCS     RVM_UH2
        ADDI.B  #7,D0
RVM_UH2 BSR     MONCOUT
        DBRA    D2,RVM_UH
        BRA     CRDO

RVM_LD_BADF MOVE.W X68FH,-(SP)  ; load failure with the
        DC.W    $FF3E           ; file still open: close it
        ADDQ.L  #2,SP
        MOVE.B  #'A',D2
RVM_LD_BAD LEA  RVM_LDTXT(PC),A0
        BSR     STROUT
        MOVE.B  #$20,D0         ; reason char always shown
        BSR     MONCOUT         ; on DOS (no VERBOSE gate)
        MOVE.B  D2,D0
        BSR     MONCOUT
        BSR     CRDO
        MOVEQ   #1,D2           ; STAT=1
        BRA     RVM_EXIT

; Exit funnel: RVM_END_OK = compiled END (0), RVM_END =
; abnormal stop (2; READY choke and VM silent stops).
RVM_END MOVEQ   #2,D2
        BRA     RVM_EXIT
RVM_END_OK MOVEQ #0,D2
RVM_EXIT BSR    FCINIT          ; close any open channels
        BSR     VH_CLEAR
        BSR     LC_CLEAR
        MOVE.W  D2,-(SP)
        DC.W    $FF4C           ; _EXIT2 with the STAT code
RVM_HALT BRA    RVM_HALT

RVM_UNITXT DC.B 'RVM UNIT ',0
RVM_LDTXT DC.B  'LOAD ERROR',0
        EVEN
