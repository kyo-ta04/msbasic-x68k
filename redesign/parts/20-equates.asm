; Equates -- variant-independent.
; Part of msbasic68k.asm -- assembled only as part of
; the combined source produced by build.py.  Do not
; assemble this file on its own.
; Sizes, virtual-ZP slots, token values.  Machine ports
; (ACIA/tape/name/SYS) and side-area bases live in
; 10-config-* (r28-64k Step 1).

; (ACIADAT/ACIASTA, the tape/name/SYS ports and BUFLEN:
; see 10-config-*.)

DSCLEN  EQU     8               ; R2.12: string descriptor size and
                                ; layout: +0 data pointer (long),
                                ; +4 length low byte, +5 length
                                ; high byte (word length, max
                                ; 65535), +6 pad (0), +7 type
                                ; $FF -- the 8-byte slot image
                                ; form (R2.11), shared by variable
                                ; slots, array elements, the temp
                                ; descriptor stack, DSCBUF and
                                ; FAC itself.  M5e: the descriptor
                                ; was 6 bytes (+4 length byte).  The
                                ; M1-M5d form (length at +0, pointer
                                ; at +1) put a longword at an odd
                                ; offset inside every descriptor --
                                ; an address error on a real 68000.
ZPSIZE  EQU     $0332           ; bytes of the ZP page to clear
                                ; (M5b: raised from $01C0 to cover
                                ; the M5b slots at $1C0 and up;
                                ; M5c: raised to cover SUBBUF and
                                ; the M5c slots at $300 and up;
                                ; M5g: +2 for PUSHBK at $330)

; --- virtual zero page slots: plain offsets from ZPBASE,
; --- referenced as SYM(A5) (A5 = ZP base, reserved;
; --- 2026-12-17 adoption, zp_a5_transform.py) ---
CHARAC  EQU     $0A
ENDCHR  EQU     $0B
COUNT   EQU     $0C
DIMFLG  EQU     $0D
VALTYP  EQU     $0E
INTFLG  EQU     $0F
DORES   EQU     $10
SUBFLG  EQU     $11
INPFLG  EQU     $12
TANSGN  EQU     $13
LINNUM  EQU     $14
; (BUF/BUFM1: see 10-config-*.)
TEMPPT  EQU     $338     ; M5a: 4-byte pointer (was a byte
                                ; offset at $97 in M1-M4, when the
                                ; temp stack did not exist yet).
                                ; R2.6a fixup (2026-12-03): moved
                                ; from ZPBASE+$190 -- TMPDSC's 3
                                ; slots run $580..$591, so slot 2's
                                ; length byte sat exactly on the
                                ; old TEMPPT cell and every PUTNEW
                                ; zeroed it (the 3-temp string
                                ; corruption).  The new home is
                                ; the free span between USRVEC
                                ; (+$334) and GCCNT (+$340); like
                                ; the GC scratch there, TEMPPT is
                                ; written by STKINI before any
                                ; read, so the INIT clear need not
                                ; cover it.
LASTPT  EQU     $33C     ; M5a: 4-byte pointer (was $98);
                                ; moved with TEMPPT (was +$194).
TMPDSC  EQU     $180     ; M5a: the temporary descriptor
                                ; stack itself, 3 descriptors of
                                ; DSCLEN bytes (NUMTMP=3), running
                                ; $180..$197 (R2.12: 8-byte slots;
                                ; was $180..$191).  It cannot sit
                                ; at the original TEMPST offset ($9C):
                                ; only 9 bytes remain before INDEX1.
                                ; The old TEMPST slot at $9C is unused
                                ; from M5a on.
INDEX1  EQU     $A5
INDEX2  EQU     $A9
RESHO   EQU     $AD
TXTTAB  EQU     $B2
VARTAB  EQU     $B6
ARYTAB  EQU     $BA
STREND  EQU     $BE
FRETOP  EQU     $C2
FRESPC  EQU     $C6
MEMSIZ  EQU     $CA
CURLIN  EQU     $CE
OLDLIN  EQU     $D0
OLDTXT  EQU     $D2
DATLIN  EQU     $D6
DATPTR  EQU     $D8
INPPTR  EQU     $DC
; (ZPBASE+$E0 was VARNAM's 2-byte home through R2.6a item 4;
; the cell is unused from item 5 on -- see VARNAM's new home
; in the extension block below.)
VARPNT  EQU     $E2
FORPNT  EQU     $E6
OPPTR   EQU     $EA
OPMASK  EQU     $EE
; --- M5e realignment (Phase 1.5 Step 1): every slot from DEFPNT
; on sits one byte higher than in M1-M5d, so that each multi-byte
; slot starts at an EVEN offset (the M1-M5d packing put the whole
; DEFPNT..CURLINP run, FAC+4, RESULT and FORSP on odd offsets --
; word/long accesses there are address errors on a real 68000).
; All references are symbolic, and FACOV/FACSIGN/ARGEXT stay
; relative to FAC/ARG, so only these EQU values change. ---
DEFPNT  EQU     $F0
DSCPNT  EQU     $F4
HIGHDS  EQU     $F8
HIGHTR  EQU     $FC
LOWDS   EQU     $100
LOWTR   EQU     $104
FAC     EQU     $108     ; R3: +0..+3 mantissa long (hidden bit),
                                ; +4 exponent, +5 FACOV, +6 FACSIGN,
                                ; +7 type byte (slot image form).
                                ; R2.12: a string FAC holds the
                                ; slot-shaped string image itself
                                ; (+0 data pointer, +4/+5 length,
                                ; +6 pad 0, +7 $FF); the owning
                                ; descriptor's address (temp slot,
                                ; variable slot or DSCBUF) lives
                                ; in FACDSC, so temp-stack
                                ; ownership, PUTSTR's copy/takeover
                                ; rule and the GC roots are
                                ; unchanged.  GARBAG refreshes the
                                ; FAC image from FACDSC on exit
                                ; when VALTYP = $FF (a GC move
                                ; updates the descriptor, not the
                                ; FAC copy).
ARG     EQU     $110     ; R3: mirrors FAC (+4 exp, +5 ARGEXT)
ARISGN  EQU     $116
FACOV   EQU     FAC+5
FACSIGN EQU     FAC+6
ARGEXT  EQU     ARG+5
FBUFPT  EQU     $118
TXTPTR  EQU     $11C
CURLINP EQU     $120
; --- M3 additions (past the original layout) ---
RESULT  EQU     $124     ; 5 bytes: FDIV/FADD work field
RESULT2 EQU     $12A     ; 5 bytes: FMULT multiplier copy / NEXT copies
MANTMP  EQU     $1D0     ; 4 bytes: M5e mantissa-long staging
                                ; (the pack's MOVE.L at FAC+1/ARG+1
                                ; is odd-addressed; loads/stores go
                                ; through this even scratch instead)
FBUFF   EQU     $130     ; 48 bytes: FOUT output buffer
EXPSGN  EQU     $160     ; FIN: exponent sign flag
TMPEXP  EQU     $161     ; FIN/FOUT: temp exponent
CPRMASK EQU     $162     ; evaluator: relational mask (performed)
CPRTYP  EQU     $163     ; evaluator: relational mask (building)
LASTOP  EQU     $164     ; evaluator: last operator index
POSX    EQU     $165     ; PRINT: current column
FORSP   EQU     $166     ; 4 bytes: FOR frame stack pointer
FORRET  EQU     $170     ; 4 bytes: FORH's parked return addr
NEXTRET EQU     $174     ; 4 bytes: NEXTH's parked return addr
                                ; (the FOR frame is pushed onto the
                                ; CPU stack, burying the JSR dispatch
                                ; return address; FORH/NEXTH therefore
                                ; exit by JMP through these slots.
                                ; The 6502 original dispatches by JMP
                                ; and never has this problem.)
SGNCPR  EQU     $16A     ; FADD: sign-compare byte
; --- M5a additions: string heap / GOSUB bookkeeping ---
DSCBUF  EQU     $198     ; 8 bytes: staging descriptor (the
                                ; original stages descriptors in FAC
                                ; itself; PUTNEW's source lives
                                ; here instead, and STRINI leaves
                                ; FACDSC pointing at it until
                                ; PUTNEW/PUTSTR consume it).
                                ; R2.12: slot-shaped like every
                                ; descriptor; +6/+7 are normalised
                                ; by STRINI/PUTNEW, so producers
                                ; stage only +0..+5.
STRNG1  EQU     $1A0     ; 4 bytes: CAT's left descriptor addr
ARGDSC  EQU     $1A4     ; 4 bytes: stacked operand's string
                                ; descriptor address (evaluator frame)
GOSUBSP EQU     $1A8     ; 4 bytes: GOSUB frame list head
                                ; (STACKTOP = no frames, as FORSP)
GOSRET  EQU     $1AC     ; 4 bytes: RETURNH's parked return
GCIDX   EQU     $1B0     ; GC: scan cursor (INDEX role)
GCLOW   EQU     $1B4     ; GC: window floor (LOWTR role;
                                ; was the original collector's
                                ; best-candidate pointer)
GCHIGH  EQU     $1B8     ; GC: window top (R2.10 stage 3;
                                ; this cell was GCFN, the
                                ; original collector's candidate
                                ; slot address, retired with it
                                ; -- same offset, layout stable)
GCDSC   EQU     $1BC     ; retired R2.10 stage 3 with the
                                ; original collector (was its
                                ; descriptor offset in slot);
                                ; cell kept for layout stability
GCSW    EQU     $1BE     ; GETSPA: "GC already ran" flag byte
                                ; (the original's DATAFLG bit)
; --- M5b additions: INPUT/READ/CONT bookkeeping ---
VARTXT  EQU     $1C0     ; 4 bytes: saved variable-list
                                ; pointer (the original's VARTXT)
                                ; while TXTPTR walks the data side
OLDCIP  EQU     $1C4     ; 4 bytes: CURLINP saved alongside
                                ; OLDTXT/OLDLIN for CONT (the port's
                                ; EXEC needs the line address, which
                                ; the original recomputes from
                                ; TXTPTR; this port keeps it)
INPST   EQU     $1C8     ; 4 bytes: INPUT statement restart
                                ; pointer (A6 at the char after the
                                ; INPUT token), for ?REDO FROM START
CONTMD  EQU     $1CC     ; 1 byte: CONT resume mode: 0 = A6
                                ; sits AT a terminator (STOP/END:
                                ; resume via EXEC), 1 = A6 sits one
                                ; byte BEFORE the statement to
                                ; re-run (statement-boundary save:
                                ; resume via FETCH).  The original
                                ; needs no such flag: its TXTPTR
                                ; convention (points at the last
                                ; char read) unifies the two cases.
GETBUF  EQU     $1CD     ; 2 bytes: GET's one-character
                                ; buffer (the char, then a NUL)
; --- M5c additions: arrays and DEF FN ---
FNPARSE EQU     $16B     ; 1 byte: GETFNM parse-only flag:
                                ; PTRGET parses the name, then
                                ; returns at PT_FNRET without
                                ; touching the scalar area (the FN
                                ; record lives in the side table)
                                ; (was $16C until 2026-12-03: that
                                ; byte is FOUTEXP -- FOUT leaves its
                                ; decimal exponent there, so printing
                                ; an FP value with a nonzero exponent
                                ; made the NEXT PTRGET take the
                                ; PT_FNRET early exit, and a LET
                                ; stored into the PREVIOUS variable's
                                ; record.  $16B was the unused
                                ; FOUTIDX slot; the equate is gone.)
ARYBLK  EQU     $178     ; 4 bytes: array block base during
                                ; PTRGET's array search/build/index
ARYDPT  EQU     $17C     ; 2 bytes: array-path nesting depth
                                ; (indexes SUBBUF levels; nested
                                ; array references in subscripts)
ELMSZ   EQU     $17E     ; 2 bytes: element size of the
                                ; array PTRGET is currently serving
; (VHASH/LCACHE/LTABLE/LBLTAB: see 10-config-*.)
LTCOUNT EQU     $1D4     ; R1-M4: 2 bytes: entries in use
LTVALID EQU     $1D6     ; R1-M4: 1 byte: table is current.
                                ; Since the R2.10 sparse step
                                ; (below) the table always
                                ; builds, so this is always
                                ; $FF after SCRATCH and FNDLIN
                                ; no longer tests it; the cell
                                ; stays for layout stability
LTSTEP  EQU     $1D7     ; R2.10: 1 byte: sparse-index step
                                ; exponent -- LTABLE holds every
                                ; 2^LTSTEP-th line (0 = dense,
                                ; the historical table).  This
                                ; was the unused byte between
                                ; LTVALID and LTMID; no USR ABI
                                ; cell lives here (the ABI cells
                                ; are FAC/ARG/USRTYP/USRVEC and
                                ; friends, documented at their
                                ; equates)
LTMID   EQU     $1D8     ; R1-M4: 2 bytes: search midpoint
                                ; (LT_BUILD borrows it for the
                                ; step value while filling)
LTSV    EQU     $1E0     ; R1-M4: 8 bytes: FNDLIN saves
                                ; D1/D2 here (no MOVEM in the
                                ; ASM.BAS subset this port keeps)
; (GCCTAB/GCLIST/GCLCAP/PSPRESV: see 10-config-*.
; STRTOPV stays here: it is derived from the config
; values MEMSIZV and PSPRESV.)
STRTOPV EQU     MEMSIZV-PSPRESV ; the string-space ceiling (initial
                                ; FRETOP / FRESPC; MEMSIZ itself is
                                ; unchanged, so the banner is too)
; --- R2-M1 additions: the integer type foundation (D1/D5/D9) ---
; R2.10 stage 2 (2026-12-17): VALTYP is now the SINGLE type
; code of the FAC value, and the FP shadow is lazy in both
; directions (the dual representation is materialised only at
; a consumer that demands the other form):
;   VALTYP = 0    FP: FAC holds the value, FACINT meaningless
;   VALTYP = 1    INT: FACINT holds the exact int32 value,
;                 the FAC shadow is STALE (do not read FAC /
;                 FAC+4 / FACSIGN / FACOV)
;   VALTYP = 2    RETIRED R2.11 (was: INT shadow-only from
;                 a tagged packed fetch; the 8-byte slot
;                 fetch is exact, so no producer remains)
;   VALTYP = 4    INT: both forms valid (FACINT + shadow)
;   VALTYP = $FF  string: FAC = string slot image, FACDSC =
;                 the owning descriptor's address (R2.12)
; The encoding is load-bearing: odd = lazy INT (code 1, the
; only shadow-stale form), even = shadow valid, so an FP core
; materialises iff (VALTYP|ARGTYP) bit 0 is set.
; Every old VALTYP sign test still works (string is the only
; negative code; INT codes are 1/2/4, so in a numeric context
; TST/BEQ = FP, TST/BNE = INT).  ARGTYP carries the same
; codes for the stacked ARG operand (string stacked operands
; arrive as $FF; RELOPS reads CPRSTR/ARGDSC, not ARGTYP).
; INTFLG is NOT part of the value type: it is PTRGET's
; variable-kind flag (the target is a % variable), packed
; with VALTYP into one word by LET as before (PTRGET leaves
; VALTYP 0/$FF for the variable kind; the value code takes
; over the cell once a value is evaluated).
; Conversion boundaries: FAC2FP/ARG2FP build the shadow from
; FACINT/ARGINT (1 -> 4); FAC2I/ARG2I derive FACINT/ARGINT
; from the shadow (2 -> 4, or -> 0 on a stale tag).  Whoever
; writes FAC as FP sets VALTYP := 0, as INT sets 1/2/4, as a
; string sets $FF.
FACINT  EQU     $1E8     ; R2-M1: 4 bytes: FAC's int32 value
ARGINT  EQU     $1EC     ; R2-M2: 4 bytes: ARG's int32 value
                                ; (restored by PERFORM2 from the
                                ; evaluator frame; same contract
                                ; as FACINT, coded by ARGTYP)
FACTYP  EQU     $1F0     ; R2-M1 cell, USR ABI ONLY since
                                ; R2.10 stage 2: USRFN clears it
                                ; before the call (the result-type
                                ; flag starts at FP) and the
                                ; routine declares an INT result
                                ; by setting FACTYP=1 + FACINT
                                ; before its RTS.  Internal code
                                ; reads VALTYP, never this cell;
                                ; between USR calls it is stale.
ARGTYP  EQU     $1F1     ; R2-M2: 1 byte: ARG's type code
                                ; (the VALTYP codes above)
USRTYP  EQU     $1F2     ; R2-M4 (D8): 1 byte: the USR
                                ; argument's type tag, mirrored
                                ; by USRFN before it calls the
                                ; user routine (which reads it at
                                ; ZPBASE+$1F2): 1 = INT argument
                                ; (FACINT holds it, and the FAC
                                ; shadow is materialised too),
                                ; 0 = FP argument in FAC.  A
                                ; legacy routine that never
                                ; touches FACTYP returns FP in
                                ; FAC, exactly as before R2.
FININT  EQU     $1F4     ; R2-M1: 4 bytes: FIN's parallel
                                ; int32 accumulator (D1)
FINFLG  EQU     $1F8     ; R2-M1: 1 byte: FIN's literal is
                                ; still an int32 candidate
; --- R2-M3 additions: integer FOR (D4) build-time state ---
FORVINT EQU     $1F9     ; R2-M3: 1 byte: FORH's variable
                                ; is a % variable
FORLINT EQU     $1FA     ; R2-M3: 1 byte: the FOR limit is
                                ; INT (1) or FP (0)
FORSINT EQU     $1FB     ; R2-M3: 1 byte: the FOR step is
                                ; INT (1) or FP (0; for a default
                                ; step, copied from FORLINT)
FORILIM EQU     $1FC     ; R2-M3: 4 bytes: the FOR limit's
                                ; FACINT (valid when FORLINT=1)
; (INTTAG retired R2.11: the slot type byte at +7 replaces
; the packed field's +5 tag; no validation remains.)
SUBBUF  EQU     $200     ; 256 bytes: subscript workspace,
                                ; 8 levels of 32 bytes (one per
                                ; array-path nesting depth):
                                ; +0 ndims byte, +2.. 15 subscript
                                ; words in declaration order
FNTOP   EQU     $300     ; 4 bytes: end of the FN definition
                                ; table (next free record)
GCEND   EQU     $304     ; 4 bytes: GC scan 3: end of the
                                ; array block currently being walked
FOUTEXP EQU     $16C     ; FOUT: decimal exponent (EXPON)
FOUTIND EQU     $16D     ; FOUT: digit/dot counter (INDX)
FINSGN  EQU     $16E     ; FIN: negative flag (SERLEN)
CPRSTR  EQU     $16F     ; evaluator: relational string flag
; --- M5d additions: math pack temps, RND state, POKE/WAIT ---
; (TEMPF1-3 / RNDX: R2.12 slot images at $388..$3A7, see the
; extension block at FACDSC; their packed 5-byte homes here
; ($308..$324) are free.  POLYPT/DEGREE/OLDOV stay put.)
POLYPT  EQU     $31A     ; 4 bytes: polynomial pointer
DEGREE  EQU     $31E     ; 1 byte: POLY's counter
OLDOV   EQU     $325     ; 1 byte: EXP's saved extension
FPWNEG  EQU     $326     ; 1 byte: FPWRT: negate-result flag
POKER   EQU     $328     ; 4 bytes: PEEK/POKE/WAIT address
                                ; (physical; the original's POKER
                                ; holds the 16-bit logical address)
ANDMSK  EQU     $32C     ; 1 byte: WAIT's AND mask
EORMSK  EQU     $32D     ; 1 byte: WAIT's XOR mask
INTEGR  EQU     $32E     ; 1 byte: QINT's low byte, kept
                                ; by INTFN (the original's
                                ; INTEGR = CHARAC, set by INT
                                ; from FACLO right after QINT)
PUSHBK  EQU     $330     ; M5g: console pushback, 1 word:
                                ; +0 valid flag (byte, nonzero =
                                ; occupied), +1 the pushed-back
                                ; character.  BRKCHK stores here;
                                ; MONRDKEY / MONPOLKEY drain it
                                ; before the ACIA (see below)
; --- GC-C1 ZP scratch (past ZPSIZE and past EXT1's USRVEC
; long at +$334; GCNEW initialises all three on every entry,
; so the INIT clear need not cover them)
GCCNT   EQU     $340     ; GC-C1: 4 bytes: work-list
                                ; entries in the current window
                                ; (GN_TIE parks its destination
                                ; here for GC_TUP)
GCAPP   EQU     $344     ; GC-C1: 4 bytes: work-list
                                ; append pointer during the
                                ; build scan (GN_TIE's winner
                                ; descriptor after GC_TFD)
GCOVF   EQU     $348     ; GC-C1: 1 byte: window build
                                ; overflowed the work list
                                ; (narrow and retry)
; --- R2.6 batch 4 additions: *LABEL state ---
CRNSS   EQU     $349     ; 1 byte: CRUNCH statement-start
                                ; flag (a '*' here is a label
                                ; definition); set at CRUNCH entry
                                ; and after a statement ':' --
                                ; CRUNCH sets it every line, so
                                ; no INIT clearing is needed
LBLVALID EQU    $34A     ; 1 byte: label table is current
                                ; (LBL_BUILD owns all three of
                                ; these cells; it writes them on
                                ; every build, before any read)
LBLDUP  EQU     $34B     ; 1 byte: a duplicate definition
                                ; was seen by the last build
LBLCOUNT EQU    $34C     ; 2 bytes: entries in LBLTAB
LBLNAM  EQU     $34E     ; 10 bytes: the normalized label
                                ; field being resolved / built
LBLNAM2 EQU     $358     ; 10 bytes: second field (the
                                ; definition under test in a
                                ; scan compare)
RENNEW  EQU     $362     ; R2.6 renum: 2 bytes each: the
RENOLD  EQU     $364     ; three arguments, the map count
RENNINC EQU     $366     ; and the header number of the
RENNCT  EQU     $368     ; line being rewritten (RENUMH
RENHDR  EQU     $36A     ; owns all five; it writes each
                                ; before any read)
RENMOV  EQU     $36C     ; 2 bytes: nonzero when phase B
                                ; actually shifted the program
                                ; (variables are then CLEARC'd on
                                ; exit: their entries do not move
                                ; with the text)
OUTTAPE EQU     $36E     ; stage 1: MONCOUT redirect flag
                                ; (1 byte): while SAVE runs, all
                                ; console output goes to the tape
                                ; DATA register instead of the ACIA.
                                ; The byte sits in the gap between
                                ; RENMOV and VARNAM; nothing else
                                ; references it.
VARNAM  EQU     $370     ; R2.6a item 5: the name buffer,
                                ; 8 bytes (was 2 at ZPBASE+$E0).
                                ; It moved instead of growing in
                                ; place so that no other ZP cell
                                ; shifts (USRVEC's bench address
                                ; among them).  Past ZPSIZE like
                                ; the GC/RENUM scratch: PTRGET
                                ; and GETFNM write all 8 bytes
                                ; before any read, so INIT need
                                ; not clear it.  Type marks keep
                                ; the original bytes: '%' sets
                                ; $80 on byte 0, '$' on byte 1
                                ; ('%' sets both, as before).

; --- token values used by name ---
DATATK  EQU     $83
REMTK   EQU     $8F
QUOTK   EQU     $E0             ; R2.6 close-2 micro-batch: the
                                ; ' comment gets its own token
                                ; (appended to RESLST after
                                ; VARPTR $DF), so LIST reproduces
                                ; ' as typed instead of folding
                                ; to REM; semantics identical
PRINTK  EQU     $99
INPHTK  EQU     $84             ; stage 2: the INPUT# statement
                                ; token (positional in the core
                                ; RESLST); LINE INPUT# checks for
                                ; it after the LINE token.
SYSTK   EQU     $9E             ; R2.6b: the SYS token (SYS is a
                                ; prefix of SYSTEM, which sits
                                ; late in RESLST; the whole-run
                                ; MATCHKW needs no guard)
INPTK   EQU     $85             ; stage 2: the INPUT statement
                                ; token; OPEN's mode parse uses
                                ; it.
FORTK   EQU     $81             ; stage 2: the FOR token, for
                                ; OPEN's FOR clause.
NEWK    EQU     $A2
MINUTK  EQU     $AB
MODTK   EQU     $D2             ; R2-M3: MOD operator token (D2);
                                ; appended to RESLST after ELSE
                                ; ($D1) so no existing token moves
IDIVTK  EQU     $D3             ; R2-M3: '\' integer-division
                                ; operator token (D2)
ROLTK   EQU     $D6             ; R2.6 batch 1: ROL token --
                                ; retired R2.7 (the RESLST slot
                                ; stays empty; kept for the
                                ; record)
RORTK   EQU     $D7             ; R2.6 batch 1: ROR token --
                                ; retired R2.7, ditto
FNTOK   EQU     $A5             ; the FN token: MATCHKW's one
                                ; glued-prefix exception (R2.7:
                                ; DEF FNname glues FN to the
                                ; name by design)
WHILTK  EQU     $EE             ; R2.7: WHILE token
WENDTK  EQU     $EF             ; R2.7: WEND token
EXITTK  EQU     $F0             ; R2.7: EXIT token (EXIT FOR /
                                ; EXIT WHILE by the next token)
AUTOTK  EQU     $F1             ; 2026-12-07: AUTO token ([R]
                                ; only, DOS-feel batch)
EDITTK  EQU     $F2             ; 2026-12-07: EDIT token ([R])
DELTK   EQU     $F3             ; 2026-12-07: DELETE token ([R])
LSTBUF  EQU     $378     ; 1 byte: LSTTXT output goes to
                                ; (A2)+ instead of the console
                                ; (EDIT/AUTO detokenize); READY
                                ; clears it, EDIT/AUTO set it
                                ; only around the detokenize
AUTON   EQU     $37A     ; AUTO: current line number
AUTOI   EQU     $37C     ; AUTO: increment
DELLO   EQU     $37E     ; DELETE: range low
DELHI   EQU     $380     ; DELETE: range high
FORSGN  EQU     $382     ; R2.12: 1 byte: FORH's step signum
                                ; (SIGN_FAC's 0/1/$FF) parked while
                                ; the frame is built; lands in the
                                ; frame's +1 byte (NEXT's exit test)
FACDSC  EQU     $384     ; R2.12: 4 bytes: the owning
                                ; descriptor's address while FAC
                                ; holds a string image (VALTYP
                                ; $FF); meaningless otherwise.
                                ; Past ZPSIZE like the GC scratch:
                                ; every string producer writes it
                                ; before any read.
TEMPF1  EQU     $388     ; R2.12: 8-byte FAC image temp 1
                                ; (POLYX saves its input here;
                                ; TAN's argument rides it too)
TEMPF2  EQU     $390     ; R2.12: 8-byte FAC image temp 2
                                ; (POLY's saved argument)
TEMPF3  EQU     $398     ; R2.12: 8-byte FAC image temp 3
                                ; (FPWR's saved exponent; TAN's
                                ; saved sine)
RNDX    EQU     $3A0     ; R2.12: 8-byte FAC image RND state;
                                ; INIT seeds it like the original's
                                ; cold start (see INIT).  Past
                                ; ZPSIZE: INIT writes the seed
                                ; before any read, and the temps
                                ; are written before read.
GOTOTK  EQU     $89             ; R2.6 batch 4: the cruncher's
RUNK    EQU     $8A             ; line-reference zone keys on
GOSUBTK EQU     $8D             ; these statement tokens
THENTK  EQU     $A7
ELSEK   EQU     $D1
RENUMK  EQU     $DD             ; R2.6 closing batch: RENUM also
                                ; keys the line-reference zone,
                                ; so a *LABEL boundary argument
                                ; survives the crunch verbatim
LBLTK   EQU     $FF             ; R2.6 batch 4: the label marker
                                ; ($DD in batch 4 as built; $DE
                                ; through the RENUM batch, which
                                ; took $DD; $FF since batch 5,
                                ; which took $DE for SPACE$ --
                                ; $FF sits outside RESLST's
                                ; growth path, so this is the
                                ; last move.  No saved tapes
                                ; with labels existed at either
                                ; move; both were sim-only.)
                                ; byte.  The cruncher emits it
                                ; for a *NAME definition; it has
                                ; no RESLST entry (a '*' word
                                ; there would eat multiplication)

