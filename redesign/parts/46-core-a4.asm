; Interpreter core, part A4 -- CRUNCH tail: '?' as PRINT,
; keyword matching (MATCHKW) and the crunch exit paths.
; R2.5: part-head alignment -- this part's code starts
; even by construction (odd-address gate, check_parity.py).
        EVEN
        CMPI.B  #$2A,D0         ; R2.6 b4: '*' at a statement
        BNE   CRNQM             ; start is a label definition:
        TST.B   CRNSS(A5)           ; emit the marker and copy the
        BEQ   CRNQM             ; name verbatim (it may spell a
        MOVE.B  #LBLTK,(A4)+    ; keyword: *END, *FOR ...).  A
        ADDQ.L  #1,A3           ; mid-statement '*' is just the
        CLR.B   CRNSS(A5)           ; multiply sign (CRNQM onward)
CRNDFN  MOVE.B  (A3),D0
        BSR   CRNALN
        BNE   CRNL              ; terminator: reprocess it in
        MOVE.B  D0,(A4)+        ; state 0 (a ':' re-arms CRNSS)
        ADDQ.L  #1,A3
        BRA   CRNDFN
CRNQM   CMPI.B  #$3F,D0         ; '?' is PRINT
        BEQ   CRNQMARK
        CMPI.B  #$27,D0         ; R2.6 closing: ' is a comment;
        BEQ   CRNQUOT           ; close-2: it stores its own
                                ; token (QUOTK), not REM's
        CMPI.B  #$20,D0         ; space: stored as-is (and the
        BEQ   CRNSTORE          ; statement-start flag stays)
        CMPI.B  #$3A,D0         ; ':' ends the statement: the
        BEQ   CRNCOL            ; next statement starts here
        CMPI.B  #$30,D0
        BCS   CRNMUST           ; below '0': try a keyword
        CMPI.B  #$3C,D0
        BCS   CRNST0            ; '0'..';' stored straight
        BRA   CRNMUST           ; (was the fall-through)
CRNCOL  MOVE.B  D0,(A4)+
        ADDQ.L  #1,A3
        MOVEQ   #0,D7           ; (also the state-5 zone exit)
        MOVE.B  #1,CRNSS(A5)
        BRA   CRNL
CRNST0  CLR.B   CRNSS(A5)
        BRA   CRNSTORE
CRNMUST BSR     MATCHKW         ; D1=1 and D6=token if a word matches
        TST.B   D1
        BEQ   CRNNOM
        MOVE.B  D6,(A4)+        ; store the token byte
        MOVEA.L A2,A3           ; source continues past the word
        CLR.B   CRNSS(A5)           ; R2.6 b4: a token is content
        CMPI.B  #REMTK,D6
        BEQ   CRNREM
        CMPI.B  #DATATK,D6
        BEQ   CRNDAT
        CMPI.B  #GOTOTK,D6      ; R2.6 b4: after these tokens a
        BEQ   CRNREF5           ; line reference follows: the
        CMPI.B  #RUNK,D6        ; line-reference zone (state 5)
        BEQ   CRNREF5           ; keeps a *NAME target verbatim
        CMPI.B  #GOSUBTK,D6
        BEQ   CRNREF5
        CMPI.B  #THENTK,D6
        BEQ   CRNREF5
        CMPI.B  #ELSEK,D6
        BEQ   CRNREF5
        CMPI.B  #RENUMK,D6      ; R2.6 closing: RENUM's argument
        BNE     CRNL            ; list too, so RENUM 100,*LBL,10
CRNREF5 MOVEQ   #5,D7         ; keeps the label name verbatim
        BRA     CRNL
CRNDAT  MOVEQ   #3,D7
        BRA     CRNL
CRNREM  MOVEQ   #2,D7
        BRA     CRNL
CRNNOM  CLR.B   CRNSS(A5)           ; R2.6 b4: a copied char, too
        MOVE.B  (A3),D0         ; R2.6a item 5 (bug ledger #2):
        CMPI.B  #$41,D0         ; a letter here means a NAME has
        BCS   CRNCP1            ; started -- copy its whole
        CMPI.B  #$5A,D0         ; alphanumeric run verbatim, with
        BHI   CRNCP1            ; no keyword matching inside it.
CRNRUN  MOVE.B  (A3)+,(A4)+     ; MATCHKW now matches by whole
        MOVE.B  (A3),D0         ; run (R2.7), so a name reaches
        BSR   CRNISN            ; here whole: copy its run
        BEQ   CRNRUN            ; verbatim (ATOM, BEFORE, FORI
        BRA   CRNL              ; and PRINTA are all names; the
CRNCP1  MOVE.B  (A3)+,(A4)+     ; packed readings FORI=.. and
        BRA     CRNL            ; PRINTA are retired with the
                                ; prefix match)
; CRNISN -- Z=1 iff D0.B is a name character (A-Z or 0-9:
; the PTRGET / ISLETC alphabet).  Clobbers D2 only.
CRNISN  CMPI.B  #$30,D0
        BCS   CRNISN_N
        CMPI.B  #$39,D0
        BLS   CRNISN_Y
        CMPI.B  #$41,D0
        BCS   CRNISN_N
        CMPI.B  #$5A,D0
        BHI   CRNISN_N
CRNISN_Y MOVEQ  #0,D2           ; Z=1: name character
        RTS
CRNISN_N MOVEQ  #1,D2           ; Z=0: not
        RTS
CRNQ    MOVE.B  D0,(A4)+
        ADDQ.L  #1,A3
        CLR.B   CRNSS(A5)           ; R2.6 b4: a string is content
        MOVEQ   #1,D7
        BRA     CRNL
CRNQMARK MOVE.B #PRINTK,(A4)+
        ADDQ.L  #1,A3
        CLR.B   CRNSS(A5)           ; R2.6 b4: a token is content
        BRA     CRNL
CRNQUOT MOVE.B  #QUOTK,(A4)+    ; R2.6 closing: ' crunched to
        ADDQ.L  #1,A3           ; the REM token; close-2: it has
        CLR.B   CRNSS(A5)           ; its own token (QUOTK) so LIST
        MOVEQ   #2,D7           ; reproduces ' as typed.  The
        BRA     CRNL            ; rest of the line copies raw
                                ; (state 2, exactly as after the
                                ; REM keyword), and every reader
                                ; that special-cases REM (FETCH,
                                ; ELSESCAN, the RENUM scan) is
                                ; taught QUOTK alongside it

;---------------------------------------------------------------------
; CRNREF -- crunch state 5, the line-reference zone (R2.6
; batch 4): the state after a GOTO / GOSUB / RUN / THEN / ELSE
; token.  Spaces, digits and ',' copy as-is (byte-identical
; to the pre-label crunch for plain line numbers, ON lists
; included); a '*' copies itself and the following name
; verbatim, so a label target survives even when it spells
; a keyword; ':' copies and returns to state 0 (CRNCOL arms
; the statement-start flag); anything else returns to state
; 0 and is reprocessed there, so THEN <statement> crunches
; exactly as before.
; CRNALN -- Z=1 iff D0.B is a letter or a digit (the label
; name alphabet).  Clobbers D2 only.
;---------------------------------------------------------------------
CRNREF  CMPI.B  #$20,D0         ; space: copy, stay
        BEQ   CRNREFS
        CMPI.B  #$2A,D0         ; '*': a label target
        BEQ   CRNREFN
        CMPI.B  #$2C,D0         ; ',': copy, stay (ON lists)
        BEQ   CRNREFS
        CMPI.B  #$3A,D0         ; ':' ends the zone
        BEQ   CRNCOL
        BSR   CRNALN
        BNE   CRNREFX           ; not alnum: leave the zone
        CMPI.B  #$39,D0         ; alnum here means a digit; a
        BHI   CRNREFX           ; letter starts a statement
CRNREFS MOVE.B  D0,(A4)+        ; (THEN PRINT ...): reprocess
        ADDQ.L  #1,A3
        BRA   CRNL
CRNREFX MOVEQ   #0,D7
        BRA   CRNNORM           ; reprocess the char in state 0
CRNREFN MOVE.B  D0,(A4)+        ; copy the '*', then the name
        ADDQ.L  #1,A3
CRNREFN1 MOVE.B (A3),D0
        BSR   CRNALN
        BNE   CRNL              ; terminator: the zone rules
        MOVE.B  D0,(A4)+        ; re-examine it next iteration
        ADDQ.L  #1,A3
        BRA   CRNREFN1
CRNALN  CMPI.B  #$30,D0
        BCS   CRNALN_N
        CMPI.B  #$39,D0
        BLS   CRNALN_Y
        CMPI.B  #$41,D0
        BCS   CRNALN_N
        CMPI.B  #$5A,D0
        BLS   CRNALN_Y
        CMPI.B  #$61,D0
        BCS   CRNALN_N
        CMPI.B  #$7A,D0
        BHI   CRNALN_N
CRNALN_Y MOVEQ  #0,D2           ; Z=1: alnum
        RTS
CRNALN_N MOVEQ  #1,D2           ; Z=0: not alnum
        RTS
CRNEND  MOVE.B  D0,(A4)+        ; store the terminating NUL
        LEA     BUF,A0
        MOVE.L  A4,D0
        SUB.L   A0,D0           ; crunched length incl. NUL
        MOVE.B  D0,COUNT(A5)
        LEA     BUF,A6
        SUBA.L  #$01,A6         ; A6 = BUF-1 for direct execution
        RTS

;---------------------------------------------------------------------
; MATCHKW -- try to match a reserved word at (A3) against RESLST.
; Out: D1.B = 1 if matched (D6.B = token, A2 = source position just
; past the word), D1.B = 0 if no word matches.
; Clobbers A1, A2, D0, D1, D2, D6.
;
; R2.7: the match is by WHOLE RUN (packed writing abolished).
; The candidate is the alphanumeric run [A-Z][A-Z0-9]* at (A3)
; -- or the single character there when it is not a letter (the
; operator entries +, *, '\', ... are one-byte words).  An
; entry matches iff its bytes equal the candidate exactly,
; allowing one trailing non-alphanumeric character that the
; entry itself carries ($ in HEX$, # in INPUT#, '(' in TAB().
; So FORI, TOKEN, FORMAT and ANDY are names, ROL16 needs no
; digit guard, INPUT$ and SYSTEM need no prefix guard, and
; the pre-R2.7 prefix guards are gone.  The one exception
; is FN: DEF FNname glues the FN token to its name by
; design in every MS-BASIC, so an FN entry ending inside a
; longer run still matches, leaving the name to follow.
; The entry's last
; character has its high bit set in the table and must equal
; the source character with the high bit stripped.
;---------------------------------------------------------------------
MATCHKW MOVEA.L A3,A2
        MOVE.B  (A2),D1
        CMPI.B  #$41,D1
        BCS   MKW1CH            ; not a letter: 1-char candidate
        CMPI.B  #$5A,D1
        BHI   MKW1CH
MKWRUN  ADDQ.L  #1,A2           ; scan the alphanumeric run
        MOVE.B  (A2),D0
        BSR   CRNISN            ; Z=1: a name character (D0 in)
        BEQ   MKWRUN
        BRA   MKWSCAN
MKW1CH  ADDQ.L  #1,A2           ; the candidate is this one char
MKWSCAN MOVE.L  A2,-(SP)        ; park the run end
        LEA     RESLST(PC),A1
        MOVEQ   #0,D6
        MOVE.B  #$80,D6         ; token counter
MKWTRY  MOVEA.L A3,A2           ; candidate cursor
MKWM    MOVE.B  (A1),D1         ; table char
        MOVE.B  D1,D2
        ANDI.B  #$7F,D2         ; strip the end-of-word flag
        CMP.B   (A2),D2
        BNE   MKWNEXT         ; mismatch
        ADDQ.L  #1,A2
        ADDQ.L  #1,A1
        TST.B   D1
        BPL   MKWM            ; not the last char: keep comparing
        CMPA.L  (SP),A2         ; entry done: where did it end?
        BEQ   MKWEND            ; exactly at the run end
        BHI   MKWOK             ; one past it: the entry ate its
                                ; own trailing $, # or ( -- a
                                ; match (A2 is past the word)
        CMPI.B  #FNTOK,D6       ; entry shorter than the run:
        BEQ   MKWOK             ; FN is the one glued prefix by
                                ; design (DEF FNname): A2 sits
                                ; just past "FN", the name
                                ; follows as a name
        BRA   MKWCONT           ; otherwise a name, not this
                                ; word (A1 is past this entry)
MKWEND  CMPI.B  #$24,(A2)       ; a '$' right at the run end: a
        BEQ   MKWCONT           ; $-sibling later in the table
                                ; (INPUT$) is meant; keep scanning
MKWOK   ADDQ.L  #4,SP           ; drop the parked run end
        MOVEQ   #1,D1           ; full word matched
        RTS
MKWCONT TST.B   (A1)            ; next entry, or the terminator?
        BEQ   MKWNO
        ADDQ.B  #1,D6
        BRA   MKWTRY
MKWNEXT MOVE.B  (A1)+,D1        ; skip to the end of this entry
        BPL   MKWNEXT
        TST.B   (A1)            ; table terminator?
        BEQ   MKWNO
        ADDQ.B  #1,D6           ; next word, next token
        BRA   MKWTRY
MKWNO   ADDQ.L  #4,SP           ; drop the parked run end
        MOVEQ   #0,D1
        RTS

;---------------------------------------------------------------------
; R1-M4 line table, R2.10 sparse step -- LTABLE holds {line
; number (2), line address (4)} entries, built by LT_BUILD on
; every RUNC (the RUN statement and the end of every STORE
; pass through RUNC), by SCRATCH (the empty table) and at the
; end of RENUM, so the table always matches the text.
; LT_BUILD first counts the lines, then picks the smallest
; power-of-two step with ceil(lines/step) <= LTCAP and enters
; every step-th line (lines 0, step, 2*step, ...).  A program
; of at most LTCAP lines gets step 1 -- the historical dense
; table, entry for entry; a longer program gets a sparser
; index instead of no table.  Overflow is impossible by
; construction, so the old linear-walk fallback for over-cap
; programs is retired (R2.10 stage 2): FNDLIN binary-searches
; for the last entry at or below the target and walks the
; links forward from there, at most step lines, producing
; exactly the old walk's result.  As with the other R1
; tables, it can only change the time a search takes, never
; its result.  Entries stay 6 bytes and LTABLE/LTCAP keep
; their geometry: 8-byte alignment was considered and set
; aside this round (it would move every side area after
; LTABLE -- on the X68K side the table region is exactly
; 12288 bytes -- for a search-speed gain the anchor walk
; already bounds).  RAM use is unchanged, so the 64K
; config's shelved RAM-pressure question is untouched.
; LT_BUILD clobbers A0/A1/D0 only, as before.
;---------------------------------------------------------------------
LT_BUILD MOVEA.L TXTTAB(A5),A0
        MOVEQ   #0,D0           ; line count (long, so the
LTB_CNT TST.L   (A0)            ; count itself cannot wrap)
        BEQ     LTB_SEL         ; end marker: counted
        ADDQ.L  #1,D0
        MOVEA.L (A0),A0
        BRA     LTB_CNT
LTB_SEL CLR.B   LTSTEP(A5)      ; step = 2^LTSTEP, value in A1
        SUBA.L  A1,A1           ; (scratch until the fill pass
        ADDQ.L  #1,A1           ; points it at LTABLE)
LTB_ST  CMPI.L  #LTCAP,D0       ; ceil(lines/step) <= LTCAP?
        BLS     LTB_ENT         ; yes: D0 is the entry count
        ADDQ.L  #1,D0           ; no: ceil-halve the count and
        LSR.L   #1,D0           ; double the step.  Halving with
        ADDQ.B  #1,LTSTEP(A5)   ; round-up k times is exactly
        ADDA.L  A1,A1           ; ceil(lines/2^k), so the loop
        BRA     LTB_ST          ; invariant holds each round
LTB_ENT MOVE.W  D0,LTCOUNT(A5)  ; entries, <= LTCAP by the loop
        MOVE.W  A1,LTMID(A5)    ; step value: the fill countdown
        MOVEA.L TXTTAB(A5),A0   ; reload (LTMID is FNDLIN's
        LEA     LTABLE,A1       ; midpoint cell, idle here; the
        MOVEQ   #1,D0           ; step fits a word -- line
LTB_L   TST.L   (A0)            ; numbers are unique 16-bit
        BEQ     LTB_OK          ; values, so step <= 512)
        SUBQ.W  #1,D0           ; lines to the next entry: the
        BNE     LTB_SK          ; first line is always entered,
        MOVE.W  4(A0),(A1)+     ; then every step-th line
        MOVE.L  A0,(A1)+
        MOVE.W  LTMID(A5),D0
LTB_SK  MOVEA.L (A0),A0
        BRA     LTB_L
LTB_OK  MOVE.B  #$FF,LTVALID(A5) ; always current now (see
        RTS                     ; LTVALID in 20-equates)

;---------------------------------------------------------------------
; FNDLIN -- find the line whose number is in LINNUM.
; Out: A0 = address of that line; if there is no such line, A0 =
; address of the first line with a greater number (or of the end
; marker).  Z=1 iff an exact match was found.  D1/D2 are
; preserved; D0/A0 are clobbered.  The table is always current
; (LT_BUILD runs at SCRATCH, RUNC and RENUM's end), so there
; is no validity test and no fallback walk from TXTTAB: the
; binary search finds the anchor, the last entry at or below
; the target, and the forward link walk from the anchor (at
; most step lines, since the next entry -- or the end marker
; -- lies within step lines and past the target) gives the
; same A0/Z the full walk would.  With no entry at or below
; the target (target below the first line, or an empty
; program) the walk starts at TXTTAB itself.
;---------------------------------------------------------------------
FNDLIN  MOVE.L  D1,LTSV(A5)         ; binary search over the table
        MOVE.L  D2,LTSV+4(A5)       ; (D1/D2 parked in ZP cells: the
        MOVEQ   #0,D1           ; exit flags must be set after
        MOVE.W  LTCOUNT(A5),D2      ; the restores, and MOVEM is
FNDBS   CMP.W   D2,D1           ; outside the kept subset)
        BCC     FNDANC          ; lo >= hi: anchor is lo-1
        MOVE.W  D1,D0
        ADD.W   D2,D0
        LSR.W   #1,D0           ; mid (lo+hi <= 2*LTCAP, no wrap)
        MOVE.W  D0,LTMID(A5)
        LSL.W   #1,D0           ; entry = LTABLE + 6*mid
        LEA     LTABLE,A0
        ADDA.W  D0,A0
        ADDA.W  D0,A0
        ADDA.W  D0,A0
        MOVE.W  (A0),D0
        CMP.W   LINNUM(A5),D0
        BHI     FNDHI           ; entry > target: hi = mid
        MOVE.W  LTMID(A5),D1        ; entry <= target: lo = mid+1
        ADDQ.W  #1,D1
        BRA     FNDBS
FNDHI   MOVE.W  LTMID(A5),D2
        BRA     FNDBS
FNDANC  TST.W   D1
        BEQ     FNDTX           ; no entry <= target
        SUBQ.W  #1,D1           ; anchor index
        LSL.W   #1,D1           ; entry = LTABLE + 6*anchor
        LEA     LTABLE,A0
        ADDA.W  D1,A0
        ADDA.W  D1,A0
        ADDA.W  D1,A0
        MOVEA.L 2(A0),A0        ; the anchor line
        BRA     FNDWLK
FNDTX   MOVEA.L TXTTAB(A5),A0   ; walk from the first line (or
FNDWLK  TST.L   (A0)            ; the end marker when empty)
        BEQ     FNDNO           ; end marker: not found
        MOVE.W  4(A0),D0
        CMP.W   LINNUM(A5),D0
        BEQ     FNDFND          ; exact match
        BHI     FNDNO           ; greater line: not found
        MOVEA.L (A0),A0         ; follow the link (<= step times)
        BRA     FNDWLK
FNDFND  MOVE.L  LTSV(A5),D1     ; D0 still holds the matched
        MOVE.L  LTSV+4(A5),D2   ; number; restore, then let the
        CMP.W   LINNUM(A5),D0   ; compare set Z=1
        RTS
FNDNO   MOVE.L  LTSV(A5),D1
        MOVE.L  LTSV+4(A5),D2
        MOVEQ   #1,D0           ; force Z=0 on the not-found exit
        RTS

;---------------------------------------------------------------------
; *LABEL support (R2.6 batch 4, N88 form).  A definition is
; the LBLTK marker byte at a line body's first non-blank byte
; (a preserved indentation run may precede it), followed
; by the name as raw text.  LBL_BUILD (called from RUNC, next
; to LT_BUILD -- so the table is rebuilt on every RUN and at
; the end of every STORE) collects {name, number, address}
; into LBLTAB.  A name is normalized to a 10-byte field: its
; first 10 name characters, zero-padded (LBL_NORM).  A
; duplicate definition keeps the first and sets LBLDUP; the
; RUN statement turns that into ?SN ERROR.  More than LBLCAP
; definitions invalidate the table, and LBLRES then resolves
; by scanning the program text -- the old LTABLE philosophy
; (LTABLE itself no longer needs a fallback since the R2.10
; sparse step): the table can only change the time a lookup
; takes, never its result.
;
; R2.7 Batch A3: LBLTAB is a 512-slot open-addressing hash
; table (16 B slots: name field, number, address; empty =
; first name byte 0, which no name byte can be).  The linear
; scan it replaces cost 17% of the interpreted boss run once
; the flagship ASM.BAS carried 256 labels; probing is O(1).
; Probing is quadratic (triangular steps, which permute all
; 512 slots): linear probing's chains reach 96 on ASM's 256
; labels and degenerate outright near a full table, while
; quadratic keeps ASM's longest chain at 16.
;---------------------------------------------------------------------
LBL_NORM MOVEQ  #10,D1          ; A3 -> name text, A2 -> field:
LBLN_L  MOVE.B  (A3),D0         ; write exactly 10 bytes, the
        BSR   CRNALN            ; name's alnum run, then zeros
        BNE   LBLN_P            ; (once the run ends, pad
        MOVE.B  D0,(A2)+        ; without re-testing the same
        ADDQ.L  #1,A3           ; terminator byte every round)
        SUBQ.W  #1,D1
        BNE   LBLN_L
        RTS
LBLN_P  CLR.B   (A2)+           ; the run is over: padding
        SUBQ.W  #1,D1
        BNE   LBLN_P
        RTS
LBL_CMP MOVEQ   #10,D1          ; A0, A2 -> two fields: Z=1
LBLC_L  MOVE.B  (A0)+,D0        ; iff all 10 bytes are equal
        CMP.B   (A2)+,D0        ; (both pointers advance)
        BNE   LBLC_R
        SUBQ.W  #1,D1
        BNE   LBLC_L
        MOVEQ   #0,D0           ; Z=1 (D0 is scratch here)
LBLC_R  RTS
LBL_HASH MOVE.L (A2),D2         ; A2 -> 10-byte field; D2.W =
        MOVE.L  4(A2),D1        ; home slot 0..511.  All 10
        EOR.L   D1,D2           ; bytes fold into 16 bits,
        MOVE.W  8(A2),D1        ; then a multiply spreads
        SWAP    D1              ; them: short names (F1..F513)
        EOR.L   D1,D2           ; fold to few distinct values,
        MOVE.L  D2,D1           ; and the multiply is what
        SWAP    D1              ; keeps their slots apart.
        EOR.W   D1,D2
        MULU.W  #40503,D2
        LSR.L   #7,D2
        ANDI.W  #LBLMASK,D2
        RTS
LBL_BUILD CLR.W LBLCOUNT(A5)
        CLR.B   LBLDUP(A5)
        CLR.B   LBLVALID(A5)
        LEA     LBLTAB,A1       ; empty every slot (LBLENTx16)
        MOVE.W  #LBLCLN,D0
LBLB_CL CLR.L   (A1)+
        DBRA    D0,LBLB_CL
        MOVEA.L TXTTAB(A5),A0
        MOVEQ   #0,D3           ; entries so far
LBLB_L  TST.L   (A0)
        BEQ   LBLB_OK           ; end marker: done
        LEA     6(A0),A3        ; first body byte
LBLB_SK CMPI.B  #$20,(A3)+      ; skip a preserved blank run
        BEQ   LBLB_SK
        CMPI.B  #LBLTK,-1(A3)   ; first non-blank is the marker?
        BNE   LBLB_NX
                                ; A3 = the definition's name
        LEA     LBLNAM(A5),A2
        BSR   LBL_NORM          ; candidate field -> LBLNAM
        MOVE.L  A0,LTSV(A5)         ; park the line across the probe
        LEA     LBLNAM(A5),A2
        BSR   LBL_HASH          ; D2.W = home slot
        MOVE.W  #63,D4          ; probe cap: past 64 probes the
                                ; table is declared full (the
                                ; text-scan fallback takes over).
                                ; The cap bounds STORE-time
                                ; rebuild cost for pathological
                                ; programs and costs only lookup
                                ; speed, never correctness (the
                                ; old LTABLE philosophy).  A
                                ; valid table's lookup chains
                                ; are no longer than its
                                ; insert chains
                                ; (later inserts cannot slip into
                                ; a chain ahead of its entry), so
                                ; LBLRES stays exact.
        MOVEQ   #1,D5           ; quadratic probe step
LBLB_PB LEA     LBLTAB,A1
        MOVE.W  D2,D0
        LSL.W   #4,D0
        ADDA.W  D0,A1
        TST.B   (A1)            ; empty slot?
        BEQ   LBLB_IN           ; yes: insert here
        MOVEA.L A1,A0
        LEA     LBLNAM(A5),A2
        BSR   LBL_CMP
        BEQ   LBLB_DUP          ; already defined: keep first
        ADD.W   D5,D2
        ANDI.W  #LBLMASK,D2
        ADDQ.W  #1,D5
        DBRA    D4,LBLB_PB
        BRA   LBLB_OVF          ; probe cap hit: table "full"
LBLB_IN CMPI.W  #LBLCAP,D3         ; cap 128 -> 160 (R2.6a item 6)
                                ; -> 512 (R2.7 Batch A2:
                                ; BCOMP.BAS reached 161 labels;
                                ; the fallback text scan cost
                                ; 2.85x on boss-compile)
        BCC   LBLB_OVF
        MOVEA.L LTSV(A5),A0         ; the line again
        LEA     LBLNAM(A5),A2
        MOVEQ   #10,D1
LBLB_CP MOVE.B  (A2)+,(A1)+
        SUBQ.W  #1,D1
        BNE   LBLB_CP
        MOVE.W  4(A0),(A1)+     ; the line's number (at +10)
        MOVE.L  A0,(A1)         ; its address (at +12)
        ADDQ.W  #1,D3
        BRA   LBLB_NX
LBLB_DUP MOVE.B #1,LBLDUP(A5)
        MOVEA.L LTSV(A5),A0
        BRA   LBLB_NX
LBLB_OVF RTS                    ; LBLVALID stays 0: LBLRES
                                ; falls back to the text scan
LBLB_OK MOVE.W  D3,LBLCOUNT(A5)
        MOVE.B  #$FF,LBLVALID(A5)
        RTS
LBLB_NX MOVEA.L (A0),A0
        BRA   LBLB_L

;---------------------------------------------------------------------
; LBLRES -- resolve a label reference.  Entered with A6/D0
; primed on the '*' (the GOTOH / GOSUBH entry state).
; Consumes '*' + name; on success A0 = the defining line's
; address and LINNUM = its number, with A6/D0 on the
; terminator after the name (LINGET's exit state) -- the
; callers then re-find the line by number through FNDLIN,
; so their tails are shared with the numeric form.  No such
; label is USERR, exactly like an undefined line number.
; LBL_SKIP -- the same consumption without resolving (ON's
; skip path); D6/D7 are preserved.
;---------------------------------------------------------------------
LBLRES  LEA     LBLNAM(A5),A2       ; collect the reference name
        MOVEQ   #0,D3           ; (significant chars stored)
LBLR_C  BSR   CHRGET
        BSR   CRNALN
        BNE   LBLR_T            ; terminator: A6/D0 sit on it
        CMPI.W  #10,D3
        BCC   LBLR_C            ; past 10: consume, don't store
        MOVE.B  D0,(A2)+
        ADDQ.W  #1,D3
        BRA   LBLR_C
LBLR_T  LEA     LBLNAM(A5),A2       ; zero-pad the field's tail
        ADDA.W  D3,A2
        MOVEQ   #10,D1
        SUB.W   D3,D1
        BRA   LBLR_PD
LBLR_PL CLR.B   (A2)+
        SUBQ.W  #1,D1
LBLR_PD TST.W   D1
        BNE   LBLR_PL
        TST.B   LBLVALID(A5)
        BEQ   LBLR_SCAN
        LEA     LBLNAM(A5),A2
        BSR   LBL_HASH          ; D2.W = home slot
        MOVE.W  #LBLPRB,D4      ; probe bound (a full table);
                                ; valid tables answer within
                                ; their insert chains (<= 64)
        MOVEQ   #1,D5           ; quadratic probe step
LBLR_PB LEA     LBLTAB,A0
        MOVE.W  D2,D0
        LSL.W   #4,D0
        ADDA.W  D0,A0
        TST.B   (A0)            ; empty slot: no such label
        BEQ   USERR
        MOVE.L  A0,LTSV(A5)         ; park the slot across CMP
        LEA     LBLNAM(A5),A2
        BSR   LBL_CMP
        BNE   LBLR_PN
        MOVEA.L LTSV(A5),A0
        MOVE.W  10(A0),LINNUM(A5)
        MOVEA.L 12(A0),A0       ; target line (the result)
        RTS
LBLR_PN ADD.W   D5,D2
        ANDI.W  #LBLMASK,D2
        ADDQ.W  #1,D5
        DBRA    D4,LBLR_PB
        BRA   USERR
LBLR_SCAN MOVEA.L TXTTAB(A5),A0     ; fallback: walk the text
LBLR_SL TST.L   (A0)
        BEQ   USERR             ; end marker: no such label
        LEA     6(A0),A3        ; first body byte
LBLR_SK CMPI.B  #$20,(A3)+      ; skip a preserved blank run
        BEQ   LBLR_SK
        CMPI.B  #LBLTK,-1(A3)
        BNE   LBLR_SN
        MOVE.L  A0,LTSV(A5)         ; park the line (A3 = the name)
        LEA     LBLNAM2(A5),A2
        BSR   LBL_NORM          ; definition field -> LBLNAM2
        LEA     LBLNAM2(A5),A0
        LEA     LBLNAM(A5),A2
        BSR   LBL_CMP
        MOVEA.L LTSV(A5),A0
        BNE   LBLR_SN
        MOVE.W  4(A0),LINNUM(A5)
        RTS
LBLR_SN MOVEA.L (A0),A0
        BRA   LBLR_SL
LBL_SKIP BSR   CHRGET           ; entered on the '*': consume
        BSR   CRNALN            ; the name; exit with A6/D0 on
        BEQ   LBL_SKIP          ; the terminator (LINGET's exit
        RTS                     ; state), D6/D7 untouched

;---------------------------------------------------------------------
; STORE -- insert/replace/delete the crunched line in BUF.
; LINNUM is the line number, COUNT the crunched length (incl. NUL).
; An empty crunched text (COUNT=1, first byte 0) only deletes.
; Mirrors the original MAIN1 + BLTU + FINI flow: delete any old
; line with this number, open a gap with BLTU, copy the new line
; in, repair all links with LNKPRG, and finish with RUNC.
;---------------------------------------------------------------------
STORE   BSR     LC_CLEAR        ; R1-M3: any program-text
                                ; edit invalidates the literal
                                ; cache (addresses change meaning)
        BSR     FNDLIN          ; A0 = target or insertion point
        BEQ   STFND           ; (branch on FNDLIN's flags at once:
                                ; any MOVE in between would eat them)
        MOVE.L  A0,LOWTR(A5)        ; not found: no old line
        MOVEQ   #0,D5
        BRA   STSIZE
STFND   MOVE.L  A0,LOWTR(A5)        ; found: D5 = old line length
        MOVE.L  (A0),D5
        SUB.L   A0,D5
STSIZE  MOVEQ   #0,D4           ; new line total size (0 if none)
        MOVE.B  BUF,D0
        BEQ   STROOM
        MOVEQ   #0,D4
        MOVE.B  COUNT(A5),D4
        ADDQ.L  #6,D4           ; link + number + text
        MOVE.L  D4,D0           ; round up to even (line alignment)
        ANDI.L  #$00000001,D0
        BEQ   STROOM
        ADDQ.L  #1,D4           ; pad byte after the NUL
STROOM  MOVE.L  VARTAB(A5),D0       ; room check before mutating
        SUB.L   D5,D0
        ADD.L   D4,D0           ; would-be new VARTAB
        CMP.L   FRETOP(A5),D0
        BHI     OMERR
        MOVE.L  D0,HIGHDS(A5)       ; stash new VARTAB
        TST.L   D5              ; delete the old line, if any
        BEQ   STINS
        MOVEA.L LOWTR(A5),A0
        MOVEA.L (A0),A1         ; source = next line
        MOVE.L  VARTAB(A5),D0
        SUB.L   A1,D0           ; bytes to slide down
        MOVEA.L A0,A2           ; destination = old line start
        BEQ   STINS
STDELL  MOVE.B  (A1)+,(A2)+
        SUBQ.L  #1,D0
        BNE   STDELL
STINS   TST.L   D4              ; insert the new line, if any
        BEQ   STFIN
        MOVEA.L LOWTR(A5),A0        ; insertion point
        MOVE.L  HIGHDS(A5),D0
        SUB.L   D4,D0           ; text end after deletion
        MOVEA.L D0,A1           ; BLTU source end
        MOVE.L  D4,D0           ; BLTU shift = new line size
        BSR     BLTU
        MOVE.W  LINNUM(A5),4(A0)    ; write the header and the text
        LEA     6(A0),A2
        LEA     BUF,A1
        MOVEQ   #0,D0
        MOVE.B  COUNT(A5),D0
STCPY   MOVE.B  (A1)+,(A2)+
        SUBQ.L  #1,D0
        BNE   STCPY
STFIN   MOVE.L  HIGHDS(A5),VARTAB(A5)
        MOVE.L  HIGHDS(A5),ARYTAB(A5)
        MOVE.L  HIGHDS(A5),STREND(A5)
        BSR     LNKPRG
        BSR     RUNC
        RTS

;---------------------------------------------------------------------
; BLTU -- block transfer up: copy the block [A0, A1) to the address
; range starting D0 bytes higher.  Copies backwards, so the block
; may overlap its destination.  (The original's BLTU.)
;---------------------------------------------------------------------
BLTU    MOVEA.L A1,A2           ; destination end = source end + shift
        ADDA.L  D0,A2
        MOVE.L  A1,D1
        SUB.L   A0,D1           ; block length
        BEQ   BLTRTS
BLTLP   MOVE.B  -(A1),-(A2)
        SUBQ.L  #1,D1
        BNE   BLTLP
BLTRTS  RTS

;---------------------------------------------------------------------
; LNKPRG -- repair every link in the program text.  The end of a
; line is found by scanning for its terminating NUL; the next line
; starts right after it, plus one pad byte if that would be odd.
; The walk stops at the end marker, which by construction sits at
; VARTAB-4.  (The original's LNKPRG does the same job for its
; 2-byte links.)
;---------------------------------------------------------------------
LNKPRG  MOVEA.L TXTTAB(A5),A0
        MOVE.L  VARTAB(A5),D0
        SUBQ.L  #4,D0           ; end marker address
LNKL1   CMP.L   A0,D0
        BEQ   LNKRTS          ; at the end marker: done
        LEA     6(A0),A1        ; scan the text for its NUL
LNKL2   TST.B   (A1)+
        BNE   LNKL2           ; A1 = one past the NUL
        MOVE.L  A1,D1           ; align the next line start to even
        SUB.L   A0,D1
        ANDI.L  #$00000001,D1
        BEQ   LNKL3
        ADDQ.L  #1,A1
LNKL3   MOVE.L  A1,(A0)         ; store the link
        MOVEA.L A1,A0
        BRA   LNKL1
LNKRTS  RTS

;---------------------------------------------------------------------
; FETCH / EXEC -- the statement execution core (the original's
; GONE + NEWSTT).  FETCH dispatches the statement at A6; EXEC
; processes the terminator after a statement: ':' fetches the next
; statement on the line, NUL moves to the next line (or back to
; READY at the end of the program / of a direct line).
; Statements are called with A6 primed on the character after the
; token and that character in D0.B.  A statement returns with A6
; pointing at its terminator.  GOTO/RUN/END/LIST drop the return
; address and continue at FETCH or READY directly.
; M5g: both FETCH and EXEC begin with BRKCHK, the CTRL-C check
; the original makes at the head of NEWSTT (JSR ISCNTC there).
; EXEC's head is the exact counterpart (A6 still at the just-
; finished statement's terminator, CURLIN still its line);
; FETCH's head covers the paths that reach a statement without
; returning through EXEC (GOTO, RUN, CONT, THEN-statement).
;---------------------------------------------------------------------
FETCH   BSR     BRKCHK          ; M5g: CTRL-C check (NEWSTT head)
        MOVE.W  CURLIN(A5),D1       ; M5b: the original's NEWSTT stores
        CMPI.W  #$FFFF,D1       ; TXTPTR in OLDTXT at every statement
        BEQ   FTGO              ; boundary (unless direct) -- INPUT's
        MOVE.L  A6,OLDTXT(A5)       ; restart and CONT-after-falloff use
        MOVE.W  D1,OLDLIN(A5)       ; it.  A6 here points at the ':' of
        MOVE.L  CURLINP(A5),OLDCIP(A5)  ; the previous statement or at
        MOVE.B  #1,CONTMD(A5)       ; text-1 of a fresh line: in both
                                ; cases one byte BEFORE the statement
                                ; FETCH is about to dispatch, so CONT
                                ; resumes through FETCH (CONTMD=1).
                                ; STOP/END overwrite the save with
                                ; the terminator position (CONTMD=0).
        ; R2.13 batch2: CHRGET inlined (hot path)
FTGO    ADDQ.L  #1,A6          ; D0 = first byte of the statement
        MOVE.B  (A6),D0
        BEQ     EXEC
        CMPI.B  #$20,D0
        BEQ.S     FTGO
        CMPI.B  #$3A,D0
        BEQ   EXEC            ; terminator: empty statement
        CMPI.B  #$80,D0
        BCS   FTLET           ; not a token: maybe an implicit LET
