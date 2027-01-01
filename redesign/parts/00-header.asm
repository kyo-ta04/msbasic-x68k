; msbasic68k.asm -- file header.
; Part of msbasic68k.asm -- assembled only as part of
; the combined source produced by build.py.  Do not
; assemble this file on its own.
; Variant-neutral front matter (history, conventions).

;=====================================================================
; MS-BASIC for MC68000 -- Phase 1 / M1+M2
;
; A faithful-in-spirit port of Microsoft BASIC M6502 v1.1
; (microsoft/BASIC-M6502, MIT), REALIO=3 (Commodore PET) configuration,
; to the MC68000, following phase1-kickoff-2026-11-18.md.  Written in
; the ASM.BAS instruction subset, no macros, so a later self-assembly
; stays possible.  Assembled on the PC with asm68k-py, run in the
; Musashi simulator.
;
; M1 scope: reset vectors + INIT, machine layer (MONCOUT / MONRDKEY /
; ISCNTC on the ACIA), banner + BYTES FREE + READY loop, line input.
; M2 scope: CHRGET/CHRGOT, CRUNCH (tokenizer), program storage,
; LINGET, statement dispatch skeleton.  Real statements: NEW, LIST,
; RUN, CLEAR, PRINT (string literals only), GOTO, END, REM, DATA
; (skip).  Everything else dispatches to ?SN ERROR.  LET and numeric
; expressions arrive in M3.
; M3 scope: evaluator, FP scalar variables, math pack core
; (FADD/FSUB/FMULT/FDIV, FIN/FOUT, INT/ABS/SGN), FOR/NEXT, numeric
; PRINT.
; M4 scope: IF...THEN, CHR$, string literals as expressions,
; PRINT completed (comma zones with the original's constants).
; Phase 1 acceptance: ASCIIART.BAS output byte-identical to the
; CBM BASIC 2 golden.
; M5a scope: GOSUB/RETURN, string variables, CAT, string
; comparison, GETSPA/GARBAG, FRE, 80-column terminal model.
; M5b scope: DATA/READ/RESTORE, INPUT (prompt, REDO, ??,
; ?EXTRA IGNORED), ON...GOTO/GOSUB, STOP/CONT, GET.
; M5c scope: arrays (DIM, implicit DIM, FP/integer/string
; elements, GC array scan), integer variables verified and
; completed (AYINT carries the original's short-constant
; -32768 bug), DEF FN / FN (numeric only, as in the original).
; M5d scope: the rest of the function table (FPWRT ^, SQR,
; LOG, EXP, SIN/COS/TAN/ATN, RND, POS, PEEK, LEN, STR$, VAL,
; ASC, LEFT$/RIGHT$/MID$) and the POKE / WAIT statements.
; With M5d the Phase 1 faithful port is complete: the only
; remaining stubs are the channel/file statements (INPUT#,
; PRINT#, LOAD, SAVE, VERIFY, CMD, SYS, OPEN, CLOSE) and USR,
; all ?SN ERROR, as decided for Phase 1.
;
; Memory layout: this source is built from parts (build.py);
; the layout comment and the address EQUs live in the config
; part (parts/10-config-sim.asm / parts/10-config-hw.asm),
; selected per variant.
;
; Program line format (all line start addresses are EVEN, so word
; and long accesses never fault on the 68000):
;   +0  link (4 bytes, absolute address of next line; the last line
;       points at the end marker, whose link field is 0)
;   +4  line number (2 bytes, 0-63999)
;   +6  tokenized text, terminated by a 0 byte
;   ... one pad byte if the total length would be odd
; The end marker is just the 4-byte zero link at VARTAB-4.
; Links are absolute and are repaired by LNKPRG after every edit
; (the original re-links after edits too; it stores 2-byte links).
;
; Tokens: $80 up, assigned in RESLST order, which is the original's
; REALIO=3 order and therefore identical to CBM BASIC 2:
;   $80 END   $81 FOR   $82 NEXT  $83 DATA  $84 INPUT# $85 INPUT
;   $86 DIM   $87 READ  $88 LET   $89 GOTO  $8A RUN    $8B IF
;   $8C RESTORE $8D GOSUB $8E RETURN $8F REM $90 STOP  $91 ON
;   $92 WAIT  $93 LOAD  $94 SAVE  $95 VERIFY $96 DEF  $97 POKE
;   $98 PRINT# $99 PRINT $9A CONT $9B LIST  $9C CLR   $9D CMD
;   $9E SYS   $9F OPEN  $A0 CLOSE $A1 GET   $A2 NEW
;   $A3 TAB(  $A4 TO    $A5 FN    $A6 SPC(  $A7 THEN  $A8 NOT
;   $A9 STEP  $AA +     $AB -     $AC *     $AD /     $AE ^
;   $AF AND   $B0 OR    $B1 >     $B2 =     $B3 <
;   $B4 SGN   $B5 INT   $B6 ABS   $B7 USR   $B8 FRE   $B9 POS
;   $BA SQR   $BB RND   $BC LOG   $BD EXP   $BE COS   $BF SIN
;   $C0 TAN   $C1 ATN   $C2 PEEK  $C3 LEN   $C4 STR$  $C5 VAL
;   $C6 ASC   $C7 CHR$  $C8 LEFT$ $C9 RIGHT$ $CA MID$ $CB GO
; Statement tokens are $80-$A2 (STMDSP has 35 entries).
;
; Register conventions:
;   A6 = TXTPTR.  It points at the LAST character read (the original
;        keeps TXTPTR in a ZP slot; the kickoff memo moves it to a
;        register).  CHRGET advances A6 then reads; CHRGOT re-reads.
;   A5 = ZP base (2026-12-17 adoption): loaded with ZPBASE at
;        INIT and reserved thereafter; every virtual-ZP slot is
;        referenced as SYM(A5) with SYM a plain offset equate.
;        USR user-routine calls save/restore A5 around the call.
;   A3 = VM PC and A4 = VM value stack (rvm flavour only; the
;        VM PC moved A5 -> A3 in the same adoption).
;   Handlers may clobber D0-D7/A0-A4 freely (A3/A4 only outside
;   the VM's live ranges); A5 and A6 are permanent.
;
; CHRGET contract (the useful half of the original's flag contract;
; the 6502 carry-for-digit trick has no 68K equivalent, so digit
; tests are explicit at call sites):
;   CHRGET: A6 += 1, then as CHRGOT.  Spaces ($20) are skipped.
;   CHRGOT: D0.B = byte at (A6); Z=1 iff it is a terminator
;           (NUL or ':'); Z=0 otherwise.
;
; Virtual zero page: the original's page-zero variables keep the
; original ORDER and, for the pre-pointer block, the original offsets
; (REALIO=3 layout of m6502.asm lines 730-942).  Pointer slots are
; widened from 2 to 4 bytes; offsets from TXTTAB on are shifted:
;   $00 GORESTART/GOSTROUT/GOAYINT/GOGIVEAYF slots (10 bytes, unused)
;   $0A CHARAC   $0B ENDCHR   $0C COUNT    $0D DIMFLG
;   $0E VALTYP   $0F INTFLG   $10 DORES    $11 SUBFLG
;   $12 INPFLG   $13 TANSGN   $14 LINNUM(2)
;   $17 BUF (input buffer, BUFLEN bytes)
;   then TEMPPT/LASTPT/TEMPST/INDEX1/INDEX2/RESHO..RESLO,
;   TXTTAB VARTAB ARYTAB STREND FRETOP FRESPC MEMSIZ (4 bytes each),
;   CURLIN(2) OLDLIN(2) OLDTXT DATLIN(2) DATPTR INPPTR,
;   (the old VARNAM(2) slot, unused since R2.6a item 5 moved
;   the 8-byte name buffer to the ZP extension block) VARPNT
;   FORPNT OPPTR OPMASK DEFPNT DSCPNT,
;   HIGHDS HIGHTR LOWDS LOWTR, FAC(8) ARG(6) ARISGN FACOV,
;   FBUFPT, TXTPTR (slot kept for layout; A6 is the live TXTPTR),
;   CURLINP (4 bytes, M2: address of the line being executed).
;=====================================================================
;
; PART MAP (2026-11-28) -- what each part holds, in rd-c build
; order.  -f/-x pairs are the faithful/EXT members of one seam;
; -l/-p pairs are the logical/physical family parts.  Parts
; marked (ext-sim) serve the check build only; (rvm) parts are
; in the rvm image only.
;
;   00-header      this file: history + ZP layout (emits nothing)
;   10-config-rd   rd layout EQUs (ZPBASE $400, machine
;                  ports, side-area bases)
;   10-config-sim  (ext-sim) sim layout EQUs (port/side
;                  values identical to rd in Step 1)
;   20-equates     sizes, ZP slots, token values
;                  (ports/side bases in 10-config-*)
;   30-entry-rd    reset vectors at $0, code from $800
;   30-entry-sim   (ext-sim) reset vectors at $0
;   40-core-a      dispatch tables, RESLST head, INIT, main loop
;   41-reslst-f/x  RESLST tail -- CONTINUES 40-core-a's byte
;                  stream; NO part-head EVEN here (see the part)
;   42-core-a2     INIT cold start
;   43-init-f/x    INIT ZP clear (x: + USRVEC clear)
;   44-core-a3     INIT tail: RND seed, CHRGET, SCRATCH
;   44-core-a3-v   (rvm) a3 variant: INIT ends in RVM_BOOT
;   45-crunch-f/x  CRUNCH tokeniser (x: &H literals)
;   46-core-a4     CRUNCH tail: keyword matching
;   47-fetch-f/x   FETCH statement fetch (x: ELSE token)
;   48-core-a5     EXEC / NEWSTT main loop head
;   48-excol-f/x   EXCOL ':' dispatch (x: ELSE clause)
;   48-core-a5b    FTLET: implicit LET
;   49-if-f/x      IF / THEN (x: ELSE)
;   4A-core-a6     GOTO and the branch core
;   4B-print-f/x   PRINT
;   4C-core-a7     PRINT TAB( / SPC( helpers
;   50-machine     ACIA primitives, BRKCHK, CRDO/STROUT, PRTDEC
;   60-core-b      FP core and the expression evaluator
;   61-fevar-f/x   FE_VAR variable fetch (x: &H literals)
;   62-core-b2     function evaluator: unary dispatch onward
;   63-feu3-f/x    function dispatch 3 (x: USR, DEEK, ...)
;   64-core-b3     statements/functions core (CHR$ onward)
;   64b-getadr-l/p GETADR: l = logical family, p = physical
;   65-banner-o/c  banner text (o: original one-liner;
;                  c: the three-line MS-BASIC 68K banner)
;   66-core-b4     messages (READY. / BYTES FREE) + core tail
;   70-ext1        EXT1 extension layer (EXT builds only)
;   70b-usr-l/p    USR: l = word vector, p = long vector
;   71-rvm         (rvm) VM runtime
;   71-rvm-s2.inc  (rvm) VM strings, arrays, string GC
;   72-rvm-code    (rvm) generated bytecode unit -- do not edit
;   73-rvm-addr    (rvm) unit load address (set by build_rvm.py)
;   99-end         END directive
;=====================================================================
