;=====================================================================
; R3 S1 spike -- bytecode VM runtime (part 71).
; Assembled only in the 'rvm' flavour (an rd fork).  The rest of
; the interpreter is linked but never entered except through the
; shared workers (FP core, FOUT, BRKCHK, MONCOUT/STROUT/CRDO)
; and the READY fall-back at END.
;
; Register contract inside the VM:
;   A3 = VM program counter (A5 = ZP base) (bytecode stream)
;   A4 = VM value-stack pointer (16-byte entries, grows up)
;        entry: +0 FP FAC image (8B), +8 int32,
;        +15 type (0=FP,1=INT,2=string).  Variable slots keep the
;        8-byte FAC-image slot at +0 (VMVARS + slot*16, R2.11;
;        type byte at +7, tag mirrored at +15); PUSHVF/STOREVF
;        copy the image, PUSHAF/STOREAF likewise (8B elements).
;        PUSHCF copies the unit FP pool's FAC images (R2.12
;        MBC2 unit form; MBC1 units are rejected at load).
;        String descriptors are slot images too: +0 data
;        pointer, +4/+5 length word (max 65535), +6 pad,
;        +7 $FF (in a stack entry the inline descriptor's +7
;        is the entry tag at +15, value 2).
;   FOR frames: 32 bytes on a stack growing down from VMFORST,
;        current frame pointer kept at RVMFORP (RAM).
;        +0 slot, +4 limit (FAC image 8B / int32 at +4 for FORI),
;        +12 step (FAC image 8B / int32 at +12), +20 step sign
;        byte (FP frames), +24 body PC.
; Opcodes match redesign/rvm/bcomp.py.
;=====================================================================

; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
VMVARS  EQU     $020000         ; variable slots (TXTTAB area, unused here)
VMVSTK  EQU     $022A00         ; value stack base
VMFORST EQU     $024200         ; FOR frame stack top
RVMFORP EQU     $024A00         ; = VMCTL+0: FOR frame pointer
VMCTL   EQU     $024A00         ; VM control cells: +0 FORP,
                                ; +4 arena bump, +8 array low-water,
                                ; +12 DATA pointer, +16/+20 GC,
                                ; +24 FP pool base, +28 string
                                ; pool base, +32 code base,
                                ; +36 user-stack pointer
                                ; (PUSH/POP, R2.6 batch 3),
                                ; +40 string PUSH pool bump
                                ; (R2.6a catch-up).
                                ; (Was $2DFF0 through S2: its
                                ; +16.. cells overlapped value-
                                ; stack entry 0 at $2E000, and
                                ; the S3-a +24..+32 cells landed
                                ; inside entries 0-2 -- a latent
                                ; collision the tape loader's
                                ; code-base cell made fatal.)
; 2026-12-04 (layout fix): the array area and the string arena
; now share ONE pool, ARENAB..ARENAE.  Strings bump UP from
; ARENAB (VMCTL+4, GC compacts down to ARENAB as before);
; arrays are allocated DOWNWARD from ARENAE and VMCTL+8 is
; their low-water mark.  Each side's limit is the other side's
; bump, so any mix works up to the pool size (~115 KB): the
; fixed split of the earlier layouts starved compiled ASM.BAS
; of strings (its ~1100 symbol names, 6 B header each, exceed
; a 15360 B arena) while compiled BCOMP needs 90614 B of
; arrays.  The control block sits below ARENAB, ordered so
; VMCTL is highest: the boot var-clear loop (nvars*16 bytes
; from VMVARS) reaches UVSTK/UVPOOL/VMVSTK/VMFORST contents
; only past ~1160 variables, and VMCTL itself past that --
; BCOMP.BAS caps its units at 500 variables.
UVSTK   EQU     $022000         ; PUSH/POP user stack: 96
                                ; entries x 16 B (the value-
                                ; stack entry format);
                                ; pointer in VMCTL+36
UVPOOL  EQU     $022600         ; string PUSH/POP pool
                                ; (R2.6a catch-up): 1024 B in
                                ; the free span above UVSTK;
                                ; bump pointer in VMCTL+40
ARENAB  EQU     $024B00         ; string arena base (pool base;
                                ; crosses the $30000 landing
                                ; zone only beyond ~46 KB of
                                ; live strings, which no current
                                ; program approaches)
ARENAE  EQU     $03F800         ; pool top (= MEMSIZ): strings
                                ; end here at the latest, arrays
                                ; descend from here

; --- tape device (the firmware/sim registers) ---------------------
TPDATA  EQU     $80E100
TPSTAT  EQU     $80E101        ; bit0: data ready, bit3: error
TPSLOT  EQU     $80E102
TPCMD   EQU     $80E103        ; 1 = rewind read pointer
TPLEN   EQU     $80E104        ; tape length, low byte first (+0..2)
RVM_TAPE_SLOT EQU 7            ; the compiled-unit tape
; R2.8 register window (shell-owned; see the R2.8 design
; memo section 7).  RVMCTL bit0 = AUTO, bit1 = VERBOSE.
; Writing 0/1/2 to RVMSTAT sets the exit status and
; returns to the shell.  TAILLEN reads the command-tail
; length (a write resets the TAILDAT cursor).
RVMCTL  EQU     $80E10C
RVMSTAT EQU     $80E10D
TAILLEN EQU     $80E10E
TAILDAT EQU     $80E10F

; RVM_BOOT (S3-a; RUN-wait added 2026-11-27): prompt READY. and
; wait for the line "RUN" + CR on the console (echoed as typed),
; then load the compiled unit from tape into RAM at RVM_CODE
; (the address build_rvm.py's two passes leave free after the
; base image), verify it (magic, declared length vs tape
; length, BSD-sum trailer over the payload), point the VMCTL
; pool/code cells at its sections, and start the VM.
; The wait matches Kyo's Tera Term timing macro: it sends
; "RUN" + CR to start the measurement and stops on the
; READY. that follows the run, so the unit must not move
; before that CR lands (no separate OK marker: Kyo keyed the
; macro on READY. instead, 2026-11-27).  Any load failure
; prints LOAD ERROR and falls back to the RUN wait
; (manual: READY. again, RUN retries) or exits with
; STAT=1 (AUTO) -- garbage is never executed.
; R2.8: in AUTO mode (RVMCTL bit0) there is no READY.
; prompt and no RUN wait -- the unit loads at once and
; every exit reports through RVMSTAT.  The manual wait
; below is the 2026-11-27 macro contract, unchanged in
; behaviour (the matcher is table-driven since R2.8
; Step4, for space: D2 = matched length so far, an 'R'
; anywhere restarts the match at length 1, exactly as
; the state machine it replaced).
RVM_BOOT BTST    #0,RVMCTL
        BNE.S     RVM_LOAD        ; AUTO: load immediately
        LEA     RDYMSG(PC),A0   ; prompt: READY. (the shared
        BSR     STROUT          ; text carries its own CRLFs;
                                ; R2.8 Step4 dropped the private
                                ; RVM_RDYMSG copy for space)
        MOVEQ   #0,D2           ; matched length (0..3)
RVM_WL  BSR     MONRDKEY        ; D0.B = next key (blocking)
        BSR     MONCOUT         ; echo it (preserves registers)
        LEA     RVM_RUNSTR(PC),A1
        CMP.B   (A1,D2.W),D0
        BEQ.S     RVM_WA          ; next char matched: advance
        CMPI.B  #'R',D0
        BEQ.S     RVM_WR          ; 'R' starts (or restarts) it
        MOVEQ   #0,D2           ; anything else: start over
        BRA     RVM_WL
RVM_WR  MOVEQ   #1,D2
        BRA     RVM_WL
RVM_WA  ADDQ.W  #1,D2
        CMPI.W  #4,D2
        BNE     RVM_WL          ; "RUN"+CR not complete yet
        BSR     CRDO            ; matched: newline, then load
        BRA.S     RVM_LOAD
RVM_RUNSTR DC.B 'RUN',$0D
; RVM_LOAD registers: D7 = tape length (payload + 2
; trailer bytes), D6 = payload length, D5 = BSD sum
; (payload, then folded to the whole-file sum for the
; UNIT line), D2.B = load-failure reason char for the
; VERBOSE LOAD ERROR suffix (preset before each check:
; T = too short, A = arena full, S = trailer sum,
; M = magic, L = declared length).  D1 = S-retry
; counter (R2.8 hw8: tape DATA reads drop bytes
; intermittently at 4 MHz -- a trailer-sum mismatch
; rewinds and re-reads the whole unit, 2 retries;
; FCINIT and the load loop leave D1 alone, and the
; counter is set only at RVM_LOAD entry so the retry
; path keeps it).
RVM_LOAD MOVEQ  #2,D1           ; S retries left
RVM_LD_AGAIN BSR FCINIT         ; channels start closed
        MOVE.B  #RVM_TAPE_SLOT,TPSLOT
        MOVE.B  #1,TPCMD        ; rewind
        MOVEQ   #0,D7
        MOVE.B  TPLEN+2,D7
        SWAP    D7              ; D7 = LEN2 << 16
        MOVE.W  TPLEN,D0        ; BE word read: LEN0<<8 | LEN1
        ROR.W   #8,D0           ; -> LEN1<<8 | LEN0
        MOVE.W  D0,D7           ; D7 = tape length (payload + 2)
        MOVE.B  #'T',D2
        CMPI.L  #36,D7
        BCS     RVM_LD_BAD      ; too short for header + END +
                                ; trailer (an empty tape lands
                                ; here, not in the poll loop)
        MOVE.L  D7,D6
        SUBQ.L  #2,D6           ; D6 = payload length
        LEA     RVM_CODE,A2     ; load destination
        LEA     VMVARS,A1       ; load limit (CMPA: an immediate
                                ; compare to An is not a 68000
                                ; instruction -- Musashi faults it)
        MOVEQ   #0,D5           ; BSD sum over the payload
        MOVE.L  D6,D4           ; payload bytes remaining
        MOVE.B  #'A',D2
RVM_LD_L CMPA.L A1,A2
        BCC     RVM_LD_BAD      ; load area full
        BSR     RVM_TPGET       ; D0.B = next tape byte
        MOVE.B  D0,(A2)+
        ROR.W   #1,D5
        ADD.W   D0,D5
        SUBQ.L  #1,D4
        BNE     RVM_LD_L
        MOVE.B  #'S',D2
        BSR     RVM_TPGET       ; trailer: the stored BSD sum
        MOVE.B  D0,D3
        LSL.W   #8,D3
        BSR     RVM_TPGET
        MOVE.B  D0,D3           ; D3.W = stored sum
        CMP.W   D5,D3
        BNE     RVM_LD_SFAIL    ; sum mismatch: retry (D1)
        MOVE.W  D3,D0           ; fold the trailer bytes in:
        LSR.W   #8,D0           ; D5 becomes the whole-file
        ROR.W   #1,D5           ; BSD sum the UNIT line and
        ADD.W   D0,D5           ; DIR both show
        ROR.W   #1,D5
        MOVEQ   #0,D0
        MOVE.B  D3,D0
        ADD.W   D0,D5
        MOVE.B  #'M',D2
        LEA     RVM_CODE,A2     ; unit base
        CMPI.W  #$4D42,(A2)     ; 'MB'
        BNE     RVM_LD_BAD
        CMPI.W  #$4332,2(A2)    ; 'C2' (R2.12: MBC1 units are
        BNE     RVM_LD_BAD      ; rejected here, never misread)
        MOVE.B  #'L',D2
        MOVE.L  8(A2),D0        ; declared total length
        CMP.L   D6,D0
        BNE     RVM_LD_BAD
        MOVEQ   #16,D1          ; header offsets must land
        BSR     RVM_CHKOFF      ; inside the payload, the DATA
        MOVEQ   #18,D1          ; offset must be even (the DATA
        BSR     RVM_CHKOFF      ; pool is read with MOVE.L),
        MOVEQ   #26,D1          ; and nvars must not let the
        BSR     RVM_CHKOFF      ; var-clear reach VMCTL -- a
        MOVEQ   #22,D1          ; sum-valid crafted unit must
        BSR     RVM_CHKOFF      ; not crash the loader (R2.8)
        BTST    #0,D0          ; D0 = DATA offset
        BNE     RVM_LD_BAD
        MOVE.W  12(A2),D0       ; nvars (12): 1184*16 bytes
        CMPI.W  #1184,D0       ; from VMVARS ends at VMCTL
        BHI     RVM_LD_BAD
        MOVEQ   #16,D1          ; FP pool base (offset at 16)
        LEA     VMCTL+24,A1
        BSR     RVM_SETCELL
        MOVEQ   #18,D1          ; string pool base (18)
        LEA     4(A1),A1
        BSR     RVM_SETCELL
        MOVEQ   #22,D1          ; DATA pool pointer (22)
        LEA     -16(A1),A1
        BSR.S     RVM_SETCELL
        MOVE.L  A0,VMCTL+16     ; DATA base (RESTORE target)
        MOVEQ   #26,D1          ; code base (26)
        LEA     20(A1),A1
        BSR.S     RVM_SETCELL
        MOVE.L  A0,VMCTL+20     ; DATA end = code base (?OD)
        MOVEA.L A0,A3           ; VM PC = code base
        MOVE.W  12(A2),D0       ; clear the variable slots:
        LSL.W   #4,D0           ; nvars (12) * 16 bytes (word
                                ; ops only: D0's high word is
                                ; never read here)
        LEA     VMVARS,A0
        TST.W   D0              ; nvars=0: skip -- the post-test
        BEQ.S     RVM_BC_D        ; loop below would run 65536 times
                                ; and wipe VMCTL/VMVSTK/VMFORST
                                ; (the VM string defect of
                                ; 2026-11-28: spool/FP/DATA/code
                                ; base cells zeroed for var-free
                                ; units)
RVM_BC  CLR.B   (A0)+
        SUBQ.W  #1,D0
        BNE     RVM_BC
RVM_BC_D
        LEA     VMVSTK,A4
        MOVE.L  #VMFORST,RVMFORP
        MOVE.L  #ARENAB,VMCTL+4
        MOVE.L  #ARENAE,VMCTL+8
        MOVE.L  #UVSTK,VMCTL+36 ; PUSH/POP stack starts empty
        MOVE.L  #UVPOOL,VMCTL+40 ; string PUSH pool starts empty
        BSR.S     RVM_UNITPR      ; "RVM UNIT <size>/<sum>"
        BRA     RVM_NEXT

; RVM_CHKOFF -- the header word at (A2,D1.W) must be a
; payload offset (< D6); returns it in D0.L, else the
; load fails (reason L, preset by the caller).
RVM_CHKOFF MOVEQ #0,D0
        MOVE.W  (A2,D1.W),D0
        CMP.L   D6,D0
        BCC     RVM_LD_BAD
        RTS

; RVM_SETCELL -- A0 = A2 + the header word at (A2,D1.W),
; stored to the VMCTL cell at (A1).  Clobbers D0, A0.
RVM_SETCELL MOVEQ #0,D0
        MOVE.W  (A2,D1.W),D0
        MOVEA.L A2,A0
        ADDA.L  D0,A0
        MOVE.L  A0,(A1)
        RTS

; RVM_TPGET -- wait for and return the next tape byte in
; D0.B (D0.L zero-extended).  Clobbers D0 only.
RVM_TPGET BTST   #0,TPSTAT
        BEQ     RVM_TPGET
        MOVEQ   #0,D0
        MOVE.B  TPDATA,D0
        RTS

; RVM_UNITPR -- print "RVM UNIT <size>/<sum>" (size =
; D7 tape length, sum = D5 whole-file BSD sum, hex 4
; digits as in DIR), then the VERBOSE TAIL echo.
; PRTDEC clobbers D0-D3; D5 and D7 survive it.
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
        BCS.S     RVM_UH2
        ADDI.B  #7,D0
RVM_UH2 BSR     MONCOUT
        DBRA    D2,RVM_UH
        BSR     CRDO
        BTST    #1,RVMCTL       ; VERBOSE: echo the tail
        BEQ.S     RVM_UPR
        BSR.S     RVM_TAILECHO
RVM_UPR RTS

; RVM_TAILECHO -- VERBOSE only: print
; TAIL <len>:"<bytes>", then reset the TAILDAT cursor
; (TAILLEN write) so the program reads the tail from
; the start.
RVM_TAILECHO LEA RVM_TAILTXT(PC),A0
        BSR     STROUT
        MOVEQ   #0,D0
        MOVE.B  TAILLEN,D0
        BSR     PRTDEC
        LEA     RVM_TAILQ(PC),A0
        BSR     STROUT          ; ':"'
        MOVEQ   #0,D2           ; count after PRTDEC (it
        MOVE.B  TAILLEN,D2      ; clobbers D0-D3)
        SUBQ.W  #1,D2
        BCS.S     RVM_TE2
RVM_TE1 MOVE.B  TAILDAT,D0
        BSR     MONCOUT
        DBRA    D2,RVM_TE1
RVM_TE2 MOVE.B  #'"',D0
        BSR     MONCOUT
        BSR     CRDO
        CLR.B   TAILLEN         ; cursor reset
        RTS

; RVM_LD_SFAIL -- trailer-sum mismatch: a dropped DATA
; byte is the usual cause (intermittent at 4 MHz), so
; rewind and re-read the whole unit while retries
; remain; the full entry sequence runs again (slot
; re-select included), so a mis-sampled select also
; recovers.  M/L/T/A failures never reach here.
RVM_LD_SFAIL TST.L D1
        BEQ.S     RVM_LD_BAD      ; retries spent: D2 = 'S'
        SUBQ.L  #1,D1
        BRA     RVM_LD_AGAIN

; RVM_LD_BAD -- load failed: print LOAD ERROR (VERBOSE
; adds the reason char in D2.B).  AUTO exits STAT=1;
; manual returns to the RUN wait (R2.8 hw8: the
; interpreter READY fall-through made RUN a no-op, so
; a failed load could not be retried -- the R2.7
; contract is READY. -> RUN retries the load).
RVM_LD_BAD LEA  RVM_LDTXT(PC),A0
        BSR     STROUT
        BTST    #1,RVMCTL
        BEQ.S     RVM_LDB2
        MOVE.B  #' ',D0
        BSR     MONCOUT
        MOVE.B  D2,D0
        BSR     MONCOUT
RVM_LDB2 BSR    CRDO
        BTST    #0,RVMCTL
        BNE.S     RVM_LDB3        ; AUTO: STAT=1 exit
        BSR     FCINIT          ; manual: same cleanup as
        BSR     VH_CLEAR        ; RVM_EXIT, then back to
        BSR     LC_CLEAR        ; the RUN wait
        BRA     RVM_BOOT
RVM_LDB3 MOVEQ  #1,D2
        BRA.S     RVM_EXIT

; Exit funnel (R2.8).  RVM_END_OK is the compiled END
; (opcode 0, STAT=0); RVM_END is every abnormal stop
; (STAT=2: VM silent stops branch here, and the READY
; choke in 44-core-a3-v routes interpreter errors,
; CTRL-C breaks and STOPs here in AUTO mode).
; RVM_EXIT restores the interpreter structures, then:
; manual mode falls back to READY (the 2026-11-27
; contract); AUTO mode writes D2.B to RVMSTAT, exits
; to the shell via SYSCTL, and halts (the firmware/sim
; stops the run on the SYSCTL write; the loop covers
; the cycles before it lands).  FCINIT/VH_CLEAR/
; LC_CLEAR clobber D0/A0 only, so D2 survives.
RVM_END MOVEQ   #2,D2
        BRA.S     RVM_EXIT
RVM_END_OK MOVEQ #0,D2
RVM_EXIT BSR    FCINIT          ; close any open channels
        BSR     VH_CLEAR        ; restore the interpreter
        BSR     LC_CLEAR        ; structures the boot path
                                ; skipped
        BTST    #0,RVMCTL
        BEQ     READY           ; manual: READY loop
        MOVE.B  D2,RVMSTAT      ; AUTO: status + shell exit
        MOVE.B  #1,SYSCTL
RVM_HALT BRA    RVM_HALT

RVM_UNITXT DC.B 'RVM UNIT ',0
RVM_TAILTXT DC.B 'TAIL ',0
RVM_TAILQ DC.B  ':"',0
RVM_LDTXT DC.B 'LOAD ERROR',0
        EVEN

; RVM_NEXT -- fetch and dispatch one opcode.  R2.8: an
; out-of-range opcode is an abnormal stop (RVM_END)
; instead of a wild table read, and the table holds
; 16-bit offsets from RVM_TAB (every handler is within
; 32 KB of the table) -- 154 bytes saved over DC.L
; entries, which funds the AUTO batch.
RVM_NEXT MOVEQ  #0,D1
        MOVE.B  (A3)+,D1
        CMPI.W  #78,D1          ; opcodes 0..77
        BCC     RVM_END         ; unknown opcode: abnormal stop
        ADD.W   D1,D1
        LEA     RVM_TAB(PC),A0
        MOVE.W  (A0,D1.W),D1
        EXT.L   D1
        ADDA.L  D1,A0
        JMP     (A0)

RVM_TAB DC.W    RVM_END_OK-RVM_TAB ; 0 END
        DC.W    RVM_LINE-RVM_TAB ; 1 LINE
        DC.W    RVM_PUSHCF-RVM_TAB ; 2 PUSHCF
        DC.W    RVM_PUSHCI-RVM_TAB ; 3 PUSHCI
        DC.W    RVM_PUSHVF-RVM_TAB ; 4 PUSHVF
        DC.W    RVM_PUSHVI-RVM_TAB ; 5 PUSHVI
        DC.W    RVM_STOREVF-RVM_TAB ; 6 STOREVF
        DC.W    RVM_STOREVI-RVM_TAB ; 7 STOREVI
        DC.W    RVM_ADDF-RVM_TAB ; 8 ADDF
        DC.W    RVM_SUBF-RVM_TAB ; 9 SUBF
        DC.W    RVM_MULF-RVM_TAB ; 10 MULF
        DC.W    RVM_DIVF-RVM_TAB ; 11 DIVF
        DC.W    RVM_ADDI-RVM_TAB ; 12 ADDI
        DC.W    RVM_CVTIF-RVM_TAB ; 13 CVTIF
        DC.W    RVM_FORF-RVM_TAB ; 14 FORF
        DC.W    RVM_NEXTF-RVM_TAB ; 15 NEXTF
        DC.W    RVM_FORI-RVM_TAB ; 16 FORI
        DC.W    RVM_NEXTI-RVM_TAB ; 17 NEXTI
        DC.W    RVM_PRINTF-RVM_TAB ; 18 PRINTF
        DC.W    RVM_PRINTI-RVM_TAB ; 19 PRINTI
        DC.W    RVM_PRINTNL-RVM_TAB ; 20 PRINTNL
        DC.W    RVM_PRINTSTR-RVM_TAB ; 21 PRINTSTR
        DC.W    RVM_JMP-RVM_TAB ; 22 JMP
        DC.W    RVM_JFALSE-RVM_TAB ; 23 JFALSE
        DC.W    RVM_CMPF-RVM_TAB ; 24 CMPF
        DC.W    RVM_NEGF-RVM_TAB ; 25 NEGF
        DC.W    RVM_NEGI-RVM_TAB ; 26 NEGI
        DC.W    RVM_ANDI-RVM_TAB ; 27 ANDI
        DC.W    RVM_ORI-RVM_TAB ; 28 ORI
        DC.W    RVM_NOTI-RVM_TAB ; 29 NOTI
        DC.W    RVM_CVTFI-RVM_TAB ; 30 CVTFI
        DC.W    RVM_SUBI-RVM_TAB ; 31 SUBI
        DC.W    RVM_MULI-RVM_TAB ; 32 MULI
        DC.W    RVM_MODI-RVM_TAB ; 33 MODI
        DC.W    RVM_CATS-RVM_TAB ; 34 CATS
        DC.W    RVM_PUSHVS-RVM_TAB ; 35 PUSHVS
        DC.W    RVM_STOREVS-RVM_TAB ; 36 STOREVS
        DC.W    RVM_PUSHSTR-RVM_TAB ; 37 PUSHSTR
        DC.W    RVM_PRINTS-RVM_TAB ; 38 PRINTS
        DC.W    RVM_GOSUB-RVM_TAB ; 39 GOSUB
        DC.W    RVM_RET-RVM_TAB ; 40 RET
        DC.W    RVM_PUSHAF-RVM_TAB ; 41 PUSHAF
        DC.W    RVM_STOREAF-RVM_TAB ; 42 STOREAF
        DC.W    RVM_PUSHAS-RVM_TAB ; 43 PUSHAS
        DC.W    RVM_STOREAS-RVM_TAB ; 44 STOREAS
        DC.W    RVM_PUSHAI-RVM_TAB ; 45 PUSHAI
        DC.W    RVM_STOREAI-RVM_TAB ; 46 STOREAI
        DC.W    RVM_DIMARR-RVM_TAB ; 47 DIMARR
        DC.W    RVM_CALLFN-RVM_TAB ; 48 CALLFN
        DC.W    RVM_READF-RVM_TAB ; 49 READF
        DC.W    RVM_READI-RVM_TAB ; 50 READI
        DC.W    RVM_POKEB-RVM_TAB ; 51 POKEB
        DC.W    RVM_DOKEW-RVM_TAB ; 52 DOKEW
        DC.W    RVM_CMPS-RVM_TAB ; 53 CMPS
        DC.W    RVM_GETADR-RVM_TAB ; 54 GETADR
        DC.W    RVM_PUSHU-RVM_TAB ; 55 PUSHU (R2.6 batch 3)
        DC.W    RVM_POPUF-RVM_TAB ; 56 POPUF (R2.6 batch 3)
        DC.W    RVM_POPUI-RVM_TAB ; 57 POPUI (R2.6 batch 3)
        DC.W    RVM_PUSHUS-RVM_TAB ; 58 PUSHUS (R2.6 chunk 1)
        DC.W    RVM_POPUS-RVM_TAB ; 59 POPUS (R2.6 chunk 1)
        DC.W    RVM_VARPTR-RVM_TAB ; 60 VARPTR (R2.6 chunk 2)
        DC.W    RVM_LOKEL-RVM_TAB ; 61 LOKE (2026-12-04 meeting: slot
                                ; reused; PUSHUSTR/POPUSTR retired —
                                ; string PUSH/POP is interpreter-only)
        DC.W    RVM_OPEN-RVM_TAB ; 62 OPEN (2026-12-06 VM file
        DC.W    RVM_CLOSE-RVM_TAB ; 63 CLOSE family; handlers in
        DC.W    RVM_PRINTF2-RVM_TAB ; 64 PRINT# parts/71-rvm-fileio.asm)
        DC.W    RVM_LINEIN-RVM_TAB ; 65 LINE INPUT#
        DC.W    RVM_POPFOR-RVM_TAB ; 66 POPFOR (R2.7 EXIT FOR)
        DC.W    RVM_INPUT-RVM_TAB ; 67 INPUT (2026-12-07: console
                                ; INPUT, compiled dialect)
        DC.W    RVM_READS-RVM_TAB ; 68 READS (2026-12-07: DATA
                                ; string READ; typed DATA pool)
        DC.W    RVM_RESTORE-RVM_TAB ; 69 RESTORE (2026-12-07)
        DC.W    RVM_READFA-RVM_TAB ; 70 READFA (2026-12-07: READ
                                ; into an array element)
        DC.W    RVM_READIA-RVM_TAB ; 71 READIA
        DC.W    RVM_READSA-RVM_TAB ; 72 READSA
        DC.W    RVM_ONJMP-RVM_TAB ; 73 ONJMP (2026-12-07)
        DC.W    RVM_ONGOSUB-RVM_TAB ; 74 ONGOSUB
        DC.W    RVM_CALLIND-RVM_TAB ; 75 CALLIND (2026-12-07 FN)
        DC.W    RVM_UFCHK-RVM_TAB ; 76 UFCHK
        DC.W    RVM_END-RVM_TAB ; 77 STOP (R2.8: abnormal stop,
                                ; STAT=2 -- BCOMP's fatal-error
                                ; STOP must not read as a normal
                                ; END to the COMPILE pipeline)

; --- helpers -----------------------------------------------------
; RVM_SLOT: D0.B = slot -> A0 = slot address.  Clobbers D0.
; (The MOVEQ #0,D0 is load-bearing: LSL.W #4 would
; otherwise shift D0's garbage bits 8-11 into the slot
; offset -- found by the R2.8 Step4 probes.)
RVM_SLOT MOVEQ  #0,D0
        MOVE.B  (A3)+,D0
RVM_SLOT2 LSL.W #4,D0
        LEA     VMVARS,A0
        ADDA.W  D0,A0
        RTS

; RVM_PUSHFAC: push FAC as an FP entry at (A4): round (the
; per-operation rounding boundary, as ST_FAC did), clear
; FACOV, copy the FAC image.  Entry FACOV byte is thus 0.
; The FACOV<$80 pre-check skips ROUND_FAC: its only other
; effects there are the FACOV<<=1 side effect (erased by
; the CLR.B below) and the exponent-0 early return, so
; the boundary is bit-identical, ?OV path included.
RVM_PUSHFAC CMPI.B #1,VALTYP(A5) ; R2.10: a lazy INT materialises
        BNE.S     RVM_PF_G        ; its shadow at this boundary
        BSR     FAC2FP
RVM_PF_G CMPI.B #$80,FACOV(A5)
        BCS.S     RVM_PF_C        ; no round-up possible
        BSR     ROUND_FAC
RVM_PF_C CLR.B  FACOV(A5)
        MOVE.L  FAC(A5),(A4)
        MOVE.L  FAC+4(A5),4(A4)
        CLR.B   7(A4)           ; entry spare = slot type byte
        CLR.B   15(A4)          ; when stored (R2.11): keep 0
        BRA.S     RVM_ADV16

; RVM_E2FAC: FAC := the FAC image at (A0), VALTYP := 0 (an FP
; shadow).  Clobbers nothing but CCR (the image carries
; FACOV=0 and the sign byte).
RVM_E2FAC CLR.B  VALTYP(A5)
        MOVE.L  (A0),FAC(A5)
        MOVE.L  4(A0),FAC+4(A5)
        RTS

; (R2.12: RVM_PK2IMG / RVM_IMG2PK / RVM_FCMP_IMG retired --
; the MBC2 FP pool holds FAC images, PUSHCF copies them, and
; the shared FCOMP_IMG compares them.)

; --- statements / stack ops --------------------------------------
RVM_LINE MOVE.B (A3)+,D0
        LSL.W   #8,D0
        MOVE.B  (A3)+,D0
        MOVE.W  D0,CURLIN(A5)
        BSR     BRKCHK
        BRA     RVM_NEXT

RVM_PUSHCF MOVEQ #0,D0
        MOVE.B  (A3)+,D0
        LSL.W   #3,D0           ; idx*8 (FAC-image pool, MBC2)
        MOVEA.L VMCTL+24,A0     ; FP pool base (from the unit)
        ADDA.W  D0,A0
        MOVE.L  (A0),(A4)       ; image copy verbatim
        MOVE.L  4(A0),4(A4)
        CLR.B   15(A4)
        BRA.S     RVM_ADV16       ; shared advance tail (R1 space)

RVM_PUSHCI MOVEQ  #0,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        LSL.L   #8,D0
        MOVE.B  (A3)+,D0
        MOVE.L  D0,8(A4)
        MOVE.B  #1,15(A4)
        BRA.S     RVM_ADV16       ; shared advance tail (R1 space)

RVM_PUSHVF BSR   RVM_SLOT        ; A0 = slot: copy the 8-byte
        MOVE.L  (A0),(A4)       ; FAC-image slot verbatim (R2.11;
        MOVE.L  4(A0),4(A4)     ; +7 type byte is 0 for FP)
        CLR.B   15(A4)
        BRA.S     RVM_ADV16

RVM_PUSHVI BSR   RVM_SLOT
        MOVE.L  8(A0),8(A4)
        MOVE.B  #1,15(A4)
RVM_ADV16 ADDA.W #16,A4         ; shared advance-and-next tail
        BRA     RVM_NEXT

RVM_STOREVF SUBA.W #16,A4
        BSR     RVM_SLOT
        MOVE.L  (A4),(A0)       ; FAC image entry -> slot image
        MOVE.L  4(A4),4(A0)
        CLR.B   7(A0)           ; slot type 0 = FP (entry spare
        CLR.B   15(A0)          ; may be stale: never trust it)
        BRA     RVM_NEXT

RVM_STOREVI SUBA.W #16,A4
        BSR     RVM_SLOT        ; A0 = slot (RVM_SLOT clobbers D0,
        MOVE.L  8(A4),8(A0)     ; so the value moves memory-to-memory)
        BRA     RVM_NEXT

; --- PUSH / POP (R2.6 batch 3) --------------------------------
; The user stack (UVSTK, pointer in VMCTL+36) holds value-
; stack-format entries (16 B: FP at +0..+4, INT at +8..+11,
; tag at +15), 96 deep.  PUSHU moves the top value-stack
; entry onto it.  POPUF / POPUI move the top user entry back
; onto the value stack, converted to the form the following
; STOREV expects: an INT entry for an FP target gets its FP
; form built by SFLOAT32; an FP entry for a % target is
; converted by FAC2INT (the interpreter's POP makes the same
; conversions through its LET tail).  Overflow is ?OM ERROR,
; an empty pop is ?FC ERROR (the interpreter's own errors;
; both labels are in this image).
RVM_PUSHU MOVEA.L VMCTL+36,A0
        CMPA.L  #UVSTK+1536,A0
        BCC     OMERR           ; full: ?OM ERROR
        SUBA.W  #16,A4
        MOVE.L  (A4),(A0)+
        MOVE.L  4(A4),(A0)+
        MOVE.L  8(A4),(A0)+
        MOVE.L  12(A4),(A0)+
        MOVE.L  A0,VMCTL+36
        BRA     RVM_NEXT

RVM_POPUF MOVEA.L VMCTL+36,A0
        CMPA.L  #UVSTK,A0
        BEQ     FCERR           ; empty: ?FC ERROR
        SUBA.W  #16,A0
        MOVE.L  A0,VMCTL+36
        MOVE.L  (A0),(A4)
        MOVE.L  4(A0),4(A4)
        MOVE.L  8(A0),8(A4)
        MOVE.L  12(A0),12(A4)
        CMPI.B  #2,15(A4)       ; string entry?
        BEQ     TMERR           ; ?TM ERROR (R2.6a catch-up:
                                ; the interpreter rules the same)
        TST.B   15(A4)          ; INT entry?
        BEQ.S     RPOPF_D         ; no: the FP form is there
        MOVE.L  8(A4),D0
        BSR     SFLOAT32        ; FAC := the FP form
        BRA     RVM_PUSHFAC     ; entry := FAC image, tag FP
RPOPF_D ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_POPUI MOVEA.L VMCTL+36,A0
        CMPA.L  #UVSTK,A0
        BEQ     FCERR           ; empty: ?FC ERROR
        SUBA.W  #16,A0
        MOVE.L  A0,VMCTL+36
        MOVE.L  (A0),(A4)
        MOVE.L  4(A0),4(A4)
        MOVE.L  8(A0),8(A4)
        MOVE.L  12(A0),12(A4)
        CMPI.B  #2,15(A4)       ; string entry?
        BEQ     TMERR           ; ?TM ERROR (R2.6a catch-up)
        TST.B   15(A4)          ; FP entry?
        BNE.S     RPOPU_D         ; no: the INT form is there
        MOVEA.L A4,A0
        BSR     RVM_E2FAC       ; FAC := the entry's FP image
        BSR     FAC2INT         ; FACINT := the converted value
RVM_PUSHFI MOVE.L FACINT(A5),8(A4) ; shared FACINT-entry tail
        MOVE.B  #1,15(A4)       ; tag := INT
RPOPU_D ADDA.W  #16,A4
        BRA     RVM_NEXT

; --- string SWAP support (R2.6 chunk 1) -----------------------
; PUSHUS / POPUS move a string variable's 8-byte descriptor
; BY VALUE through the user stack (tag 2 at +15).  They exist
; only as the compiled form of SWAP: the value stack cannot
; carry a string variable across a store to that variable,
; because PUSHVS entries point at the variable's own descriptor
; (STOREVS to it rewrites what a stacked entry still names).
; A descriptor copy could in principle go stale if a GC move
; updated the variable's descriptor while the copy sat on the
; stack; the SWAP sequence (PUSHUS, PUSHUS, POPUS, POPUS)
; allocates nothing between push and pop, so no GC can run
; inside the window.  Overflow / empty mirror PUSHU's errors.
RVM_PUSHUS BSR  RVM_SLOT         ; A0 = the variable's descriptor
        MOVEA.L VMCTL+36,A1
        CMPA.L  #UVSTK+1536,A1
        BCC     OMERR           ; full: ?OM ERROR
        MOVE.L  (A0),(A1)       ; descriptor copy: data pointer
        MOVE.L  4(A0),4(A1)     ; length word, pad, type $FF
        MOVE.B  #2,15(A1)       ; tag := string
        ADDA.W  #16,A1
        MOVE.L  A1,VMCTL+36
        BRA     RVM_NEXT

RVM_POPUS MOVEA.L VMCTL+36,A1
        CMPA.L  #UVSTK,A1
        BEQ     FCERR           ; empty: ?FC ERROR
        SUBA.W  #16,A1
        MOVE.L  A1,VMCTL+36
        BSR     RVM_SLOT        ; A0 = target descriptor
        MOVE.L  (A1),(A0)       ; descriptor copy back
        MOVE.L  4(A1),4(A0)
        BRA     RVM_NEXT

; FP binary ops: pop right -> FAC, pop left -> ARG, core, push
; FAC.  Entries are FAC images, so the prologue is two long
; copies plus SGNCPR (R1; was LD_FAC/LD_ARG unpacks).
RVM_BINPRO SUBA.W #16,A4       ; R2.10: both operands are FP
                                ; images; the handlers enter the
                                ; cores past the materialise test
                                ; (FAD_M2/FMU_M2/FDV_M2), so the
                                ; type cells need no clearing
        MOVE.L  (A4),FAC(A5)
        MOVE.L  4(A4),FAC+4(A5)
        SUBA.W  #16,A4
        MOVE.L  (A4),ARG(A5)
        MOVE.L  4(A4),ARG+4(A5) ; ARGEXT=0, ARISGN=sign ride along
        MOVE.B  6(A4),SGNCPR(A5)
        MOVE.B  FACSIGN(A5),D0
        EOR.B   D0,SGNCPR(A5)
        RTS

RVM_ADDF BSR    RVM_BINPRO
        BSR     FAD_M2          ; core past the materialise test
        BRA     RVM_PF_G        ; FP result: no lazy-INT test

RVM_SUBF BSR    RVM_BINPRO
        EORI.B  #$FF,FACSIGN(A5)    ; FSUB's flip, inline: SGNCPR
        EORI.B  #$FF,SGNCPR(A5)     ; toggles with the FAC sign
        BSR     FAD_M2
        BRA     RVM_PF_G

RVM_MULF BSR    RVM_BINPRO
        BSR     FMU_M2
        BRA     RVM_PF_G

RVM_DIVF BSR    RVM_BINPRO
        BSR     FDV_M2
        BRA     RVM_PF_G

; INT binary ops: D1 = right, D0 = left, result to 8(A4).
RVM_BINPROI SUBA.W #16,A4
        MOVE.L  8(A4),D1
        SUBA.W  #16,A4
        MOVE.L  8(A4),D0
        RTS

RVM_ADDI BSR    RVM_BINPROI
        ADD.L   D1,D0
        MOVE.L  D0,8(A4)
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_SUBI BSR    RVM_BINPROI
        SUB.L   D1,D0
        MOVE.L  D0,8(A4)
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_MULI BSR    RVM_BINPROI
        MOVE.L  D0,D2
        MULU.W  D1,D2           ; alo * blo
        MOVE.L  D0,D3
        SWAP    D3
        MULU.W  D1,D3           ; ahi * blo
        SWAP    D3
        ADD.L   D3,D2
        MOVE.L  D1,D3
        SWAP    D3
        MULU.W  D0,D3           ; bhi * alo
        SWAP    D3
        ADD.L   D3,D2
        MOVE.L  D2,8(A4)
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_ANDI BSR    RVM_BINPROI
        AND.L   D1,D0
        MOVE.L  D0,8(A4)
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_ORI  BSR    RVM_BINPROI
        OR.L    D1,D0
        MOVE.L  D0,8(A4)
        ADDA.W  #16,A4
        BRA     RVM_NEXT

RVM_NOTI SUBA.W #16,A4
        NOT.L   8(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_NEGI SUBA.W #16,A4
        NEG.L   8(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_MODI BSR    RVM_BINPROI     ; D1 = divisor, D0 = dividend
        MOVE.L  D0,D7           ; sign of dividend (result sign)
        TST.L   D0
        BPL.S     RVM_MD1
        NEG.L   D0
RVM_MD1 TST.L   D1
        BPL.S     RVM_MD2
        NEG.L   D1
RVM_MD2 MOVE.L  D0,D2           ; ua (working remainder)
        MOVE.L  D1,D3           ; ub
        BEQ     RVM_END         ; /0: spike halts to READY
RVM_MDT CMP.L   D3,D2
        BCS.S     RVM_MDD         ; ua < ub: done
        MOVE.L  D3,D4           ; shifted divisor
RVM_MDS MOVE.L  D4,D6
        ADD.L   D6,D6
        BCS.S     RVM_MDSUB       ; overflow: use current D4
        CMP.L   D2,D6
        BHI.S     RVM_MDSUB
        MOVE.L  D6,D4
        BRA     RVM_MDS
RVM_MDSUB SUB.L D4,D2
        BRA     RVM_MDT
RVM_MDD TST.L   D7
        BPL.S     RVM_MDP
        NEG.L   D2
RVM_MDP MOVE.L  D2,8(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_NEGF SUBA.W #16,A4
        NOT.B   6(A4)           ; flip the image sign byte (entry
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_CVTIF SUBA.W #16,A4
        MOVE.L  8(A4),D0
        BSR     SFLOAT32
        BRA     RVM_PUSHFAC

RVM_CVTFI SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC       ; VALTYP := 0: FAC2INT takes the
        BSR     FAC2INT         ; FP chain (the interpreter
                                ; maintains this in FRMEVL; the
                                ; VM does it here)
        MOVE.L  FACINT(A5),8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

RVM_CMPF MOVEQ  #0,D3
        MOVE.B  (A3)+,D3        ; relation code
        SUBA.W  #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC       ; FAC := right
        SUBA.W  #16,A4
        MOVEA.L A4,A0
        BSR     FCOMP_IMG    ; D0: 1 if left<right, 0 eq, -1 gt
RVM_CM_TAIL MOVEQ #0,D2         ; shared with CMPS: D0 in {1,0,-1},
                                ; D3 = relation, A4 = result entry
        TST.B   D3
        BEQ.S     RVM_CM_EQ
        CMPI.B  #1,D3
        BEQ.S     RVM_CM_NE
        CMPI.B  #2,D3
        BEQ.S     RVM_CM_LT
        CMPI.B  #3,D3
        BEQ.S     RVM_CM_GT
        CMPI.B  #4,D3
        BEQ.S     RVM_CM_LE
        CMPI.B  #1,D0           ; >= : true unless D0 = 1
        BNE.S     RVM_CM_T        ; (left < right); D0 = -1 or 0
        BRA.S   RVM_CM_ST
RVM_CM_EQ TST.B  D0
        BEQ.S     RVM_CM_T
        BRA.S   RVM_CM_ST
RVM_CM_NE TST.B  D0
        BNE.S     RVM_CM_T
        BRA.S   RVM_CM_ST
RVM_CM_LT CMPI.B #1,D0
        BEQ.S     RVM_CM_T
        BRA.S   RVM_CM_ST
RVM_CM_GT CMPI.B #-1,D0
        BEQ.S     RVM_CM_T
        BRA.S   RVM_CM_ST
RVM_CM_LE TST.B  D0
        BPL.S     RVM_CM_T
        BRA.S   RVM_CM_ST
RVM_CM_T MOVEQ  #-1,D2
RVM_CM_ST MOVE.L D2,8(A4)
        MOVE.B  #1,15(A4)
        BRA     RVM_ADV16       ; shared advance tail (R1 space)

; --- FOR / NEXT ----------------------------------------------------
; RVM_FSCAN: D6 = slot.  MS-BASIC's NEXT unwinds the control stack
; to the frame for its variable, discarding frames pushed inside
; it (a GOTO out of a FOR body leaves the frame behind).  The VM
; originally assumed the top frame is always ours ("top frame
; rules"), which ASCIIART's IF..GOTO loop exit breaks.  Scan up
; from RVMFORP for our slot, drop everything above it, return
; A1 = frame with RVMFORP updated.  No match: stop (RVM_END).
RVM_FSCAN MOVE.L RVMFORP,A1
RVM_FSC1 CMP.B   (A1),D6
        BEQ.S   RVM_FSC2
        ADDA.W  #32,A1
        MOVE.L  #VMFORST,D0
        CMP.L   D0,A1
        BCC     RVM_END
        BRA.S   RVM_FSC1
RVM_FSC2 MOVE.L A1,RVMFORP
        RTS

RVM_FORF MOVEQ  #0,D6
        MOVE.B  (A3)+,D6        ; slot
        MOVEQ   #0,D0           ; FOR entry check (2026-12-04): park
        MOVE.B  (A3),D0         ; the 4-byte exit offset, assembled
        LSL.L   #8,D0           ; BYTE-WISE in D0 and pushed as one
        MOVE.B  1(A3),D0        ; long.  The stream is byte-packed,
        LSL.L   #8,D0           ; so the operand may sit at an ODD
        MOVE.B  2(A3),D0        ; address: a MOVE.L (A5) there raises
        LSL.L   #8,D0           ; Address Error on a real 68000 (the
        MOVE.B  3(A3),D0        ; plain sim tolerates it -- the RVM
        MOVE.L  D0,-(SP)        ; hardware failure of 2026-12-05).
                                ; Byte pushes to -(SP) are NOT used:
                                ; on the 68000 they move SP by 2 each.
        ADDA.W  #4,A3           ; body PC
                                ; (stored at 24(A1) below) skips it
        SUBA.W  #16,A4          ; step entry
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BSR     SIGN_FAC
        MOVE.L  D0,-(SP)        ; step sign
        MOVE.L  RVMFORP,A1
        SUBA.W  #32,A1
        MOVE.L  A1,RVMFORP
        MOVE.B  D6,(A1)
        MOVE.L  (SP)+,D0
        MOVE.B  D0,20(A1)
        SUBA.W  #16,A4          ; limit entry (now at A4, step at A4+16)
        MOVE.L  (A4),4(A1)      ; FAC images: limit +4..+11,
        MOVE.L  4(A4),8(A1)     ; step +12..+19 (32B frame)
        MOVE.L  16(A4),12(A1)
        MOVE.L  20(A4),16(A1)
        MOVE.L  A3,24(A1)       ; body PC
        MOVEQ   #0,D0
        MOVE.B  (A1),D0         ; the add -- FAC := the variable,
        BSR     RVM_SLOT2
        BSR     LD_SLOT         ; FAC := variable (8-byte slot)
        BSR     FAC2FP          ; FCMP reads the shadow
        LEA     4(A1),A0
        BSR     FCOMP_IMG    ; vs limit image
        MOVE.B  20(A1),D1
        SUB.B   D1,D0
        BEQ     RVM_FOREX       ; empty: pop frame, take the exit
        ADDQ.L  #4,SP           ; not empty: drop the parked offset
        BRA     RVM_NEXT

RVM_NEXTF MOVEQ  #0,D6
        MOVE.B  (A3)+,D6        ; slot operand: find OUR frame
        BSR     BRKCHK
        BSR     RVM_FSCAN       ; A1 = frame (stale frames left
                                ; above it by GOTO exits discarded)
        MOVE.L  12(A1),FAC(A5)      ; FAC := step image (FP)
        MOVE.L  16(A1),FAC+4(A5)
        MOVE.L  A1,-(SP)        ; FADD_CORE clobbers A1/A2 (as in
        MOVEQ   #0,D0
        MOVE.B  (A1),D0         ; out the add on the stack
        BSR     RVM_SLOT2       ; A0 = var slot (D0 = slot)
        BSR     LD_ARG_SLOT     ; ARG := var (slot image/INT)
        CLR.B   VALTYP(A5)      ; FAC is the step FP image
        BSR     FADD_CORE       ; FAC := var + step (materialises)
        MOVEA.L (SP),A1
        MOVEQ   #0,D0
        MOVE.B  (A1),D0
        BSR     RVM_SLOT2
        BSR     ST_SLOT         ; var := FAC (FP result)
        MOVEA.L (SP)+,A1
        LEA     4(A1),A0
        BSR     FCOMP_IMG    ; D0 vs limit image
        MOVE.B  20(A1),D1
        SUB.B   D1,D0
        BEQ.S     RVM_NFX
        MOVEA.L 24(A1),A3
        BRA     RVM_NEXT
RVM_NFX MOVE.L  A1,D0
        ADD.L   #32,D0
        MOVE.L  D0,RVMFORP
        BRA     RVM_NEXT

RVM_FORI MOVEQ  #0,D6
        MOVE.B  (A3)+,D6
        MOVEQ   #0,D0           ; FOR entry check: park the exit
        MOVE.B  (A3),D0         ; offset, assembled BYTE-WISE in D0
        LSL.L   #8,D0           ; and pushed as one long (odd-address
        MOVE.B  1(A3),D0        ; operand -- see RVM_FORF)
        LSL.L   #8,D0
        MOVE.B  2(A3),D0
        LSL.L   #8,D0
        MOVE.B  3(A3),D0
        MOVE.L  D0,-(SP)
        ADDA.W  #4,A3           ; body PC skips it
        MOVE.L  RVMFORP,A1
        SUBA.W  #32,A1
        MOVE.L  A1,RVMFORP
        MOVE.B  D6,(A1)
        SUBA.W  #16,A4          ; step entry
        MOVE.L  8(A4),12(A1)
        SUBA.W  #16,A4          ; limit entry
        MOVE.L  8(A4),4(A1)
        MOVE.L  A3,24(A1)
        MOVEQ   #0,D0
        MOVE.B  (A1),D0         ; the add
        BSR     RVM_SLOT2       ; A0 = the variable's slot
        MOVE.L  8(A0),D0
        CMP.L   4(A1),D0
        BEQ.S   RFI_RUN         ; equal: run
        BGT.S   RFI_UP
        TST.L   12(A1)          ; below: empty iff step < 0
        BMI.S   RVM_FOREX
        BRA.S   RFI_RUN
RFI_UP  TST.L   12(A1)          ; above: empty iff step >= 0
        BPL.S   RVM_FOREX
RFI_RUN ADDQ.L  #4,SP           ; not empty: drop the parked offset
        BRA     RVM_NEXT
; RVM_FOREX: the FOR entry check's shared empty-range exit.  The
; exit offset is parked at (SP), A1 = the frame: pop the frame
; (as RVM_NFX/RVM_NIX do) and continue at code base + offset --
; the instruction after the matching NEXT.
RVM_FOREX MOVE.L (SP)+,D0
        MOVEA.L VMCTL+32,A3
        ADDA.L  D0,A3
        BRA     RVM_NFX         ; (shares NEXTF's frame pop)

RVM_NEXTI MOVEQ  #0,D6
        MOVE.B  (A3)+,D6        ; slot operand: find OUR frame
        BSR     BRKCHK
        BSR     RVM_FSCAN       ; A1 = frame (stale frames left
                                ; above it by GOTO exits discarded)
        MOVEQ   #0,D0
        MOVE.B  (A1),D0
        BSR     RVM_SLOT2       ; A0 = var slot
        MOVE.L  12(A1),D1       ; step
        MOVE.L  8(A0),D0
        ADD.L   D1,D0
        MOVE.L  D0,8(A0)        ; var += step
        TST.L   D1
        BPL.S     RVM_NIP
        CMP.L   4(A1),D0        ; step<0: exit iff var < limit
        BLT.S     RVM_NIX
        BRA.S     RVM_NIB
RVM_NIP CMP.L   4(A1),D0        ; step>=0: exit iff var > limit
        BGT.S     RVM_NIX
RVM_NIB MOVEA.L 24(A1),A3
        BRA     RVM_NEXT
RVM_NIX BRA     RVM_NFX         ; NEXTI exit = NEXTF exit

; RVM_POPFOR (R2.7 EXIT FOR): operand = slot.  Find the FOR's
; frame (discarding any frames pushed inside it, e.g. by a
; nested FOR abandoned via GOTO), pop it, and fall through --
; the compiler emits a JMP to just past the matching NEXT right
; after this opcode.  The frame is guaranteed present: EXIT FOR
; compiles inside its loop, and the FORF/FORI entry check jumps
; past the NEXT (hence past the EXIT) on an empty range.
RVM_POPFOR MOVEQ #0,D6
        MOVE.B  (A3)+,D6        ; slot operand
        BSR     RVM_FSCAN       ; A1 = frame
        BRA     RVM_NFX         ; pop it (RVMFORP = A1+32)

; --- PRINT ---------------------------------------------------------
RVM_PRINTF SUBA.W #16,A4
        MOVEA.L A4,A0
        BSR     RVM_E2FAC
        BRA.S     RVM_PRTF
RVM_PRINTI SUBA.W #16,A4
        MOVE.L  8(A4),D0
        BSR     SFLOAT32
RVM_PRTF BSR    FOUT            ; FOUT's buffer carries the sign
                                ; space itself, as in PRINT
        LEA     FBUFF(A5),A0
        BSR     STROUT
        MOVE.B  #$20,D0         ; trailing space
        BSR     MONCOUT
        BRA     RVM_NEXT

RVM_PRINTNL BSR  CRDO
        BRA     RVM_NEXT

RVM_PRINTSTR MOVEQ #0,D2
        MOVE.B  (A3)+,D2        ; string pool index
        MOVEA.L VMCTL+28,A0     ; string pool base (unit)
RVM_PSS TST.W   D2
        BEQ.S     RVM_PSF
        MOVE.W  (A0)+,D1
        ADDA.W  D1,A0
        BTST    #0,D1           ; entries padded to even (bcomp)
        BEQ.S     RVM_PS1
        ADDQ.L  #1,A0
RVM_PS1 SUBQ.W  #1,D2
        BRA     RVM_PSS
RVM_PSF MOVE.W  (A0)+,D1        ; length
        BEQ     RVM_NEXT
RVM_PSL MOVE.B  (A0)+,D0
        BSR     MONCOUT
        SUBQ.W  #1,D1
        BNE     RVM_PSL
        BRA     RVM_NEXT

; --- jumps ---------------------------------------------------------
; RVM_JMP / RVM_JFALSE live in 71-rvm-hi.asm (2026-12-07:
; the DATA/ON opcode table growth pushed the main runtime
; into the $7000 kernel window).

