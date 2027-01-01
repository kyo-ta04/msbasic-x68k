; Configuration -- Human68k (.X) spike variant.
; Same geometry as 10-config-rd.asm, but every fixed address is a
; .bss label instead of an absolute EQU, so HLK emits relocation
; entries and the .X loads at any address (probe1.s, 2026-12-15).
; FNTAB and LBLTAB are separate here (rd-c shared $18000 until
; R2.12 moved FNTABV to $1A000; Human68k never overlapped).
; No machine ports: console I/O is DOS (50-machine-x68k.asm),
; file statements are stubbed (70-ext1-filestub-x68k.asm).

        .bss
ZPBASE  DS.B    $400            ; virtual zero page (slots to +$36E)
VHASH   DS.B    4096            ; 512x8
        DS.B    1               ; pad so BUF stays even
BUFM1   DS.B    1               ; sentinel byte before BUF
BUF     DS.B    256             ; line input buffer
LCACHE  DS.B    4096            ; 128x32
LTABLE  DS.B    12288           ; 2048x6
GCCTAB  DS.B    512             ; 256 words
GCLIST  DS.B    28672           ; 2 x 1792x8
FNTABV  DS.B    $480            ; FN definition table, 64 records
LBLTAB  DS.B    8192            ; 512x16
TXTTABV DS.B    129024          ; user area: program/vars/strings
X68STK  DS.B    32768           ; CPU stack (FOR/GOSUB frames ride SP)
        EVEN
INMODE  DS.B    1               ; wrapper: 0 interactive, 1 script
        EVEN
INPOS   DS.L    1               ; script buffer cursor
INLEN   DS.L    1               ; script buffer length
INBUF   DS.B    65536           ; stdin preload (redirect mode)
        EVEN
X68NAME DS.B    128             ; stage2: filespec name, NUL-term.
X68RBUF DS.B    4096            ; stage2: LOAD read buffer
X68WBUF DS.B    4096            ; stage2: SAVE write buffer
X68FILBUF DS.B  64              ; stage2c: _FILES search buffer (53)
        DS.B    1               ; pad so FBUF stays even
FBUFM1  DS.B    1               ; stage2b: ',' sentinel before FBUF
FBUF    DS.B    256             ; stage2b: INPUT#/INPUT$ staging
X68CHBUF DS.B   12288           ; stage2b: 3 channel read buffers
X68CMDPTR DS.L  1               ; command-line text (PSP+$20)
X68CMDLEN DS.L  1               ; command-line length
X68ARGQP DS.L   1               ; stage3c: queued INPUT args cursor
X68ARGQL DS.L   1               ; stage3c: queued INPUT args length
X68ARGQ DS.B    512             ; stage3c: arg tokens + CR each
X68VERB DS.B    1               ; -v: verbose banner/unit line
        EVEN
        EVEN
X68FH   DS.W    1               ; stage2: LOAD/SAVE handle
X68OUTFH DS.W   1               ; MONCOUT redirect handle, -1=console
X68WPOS DS.W    1               ; write buffer fill
X68WERR DS.B    1               ; write error flag
        EVEN
        .text

MEMSIZV EQU     TXTTABV+129024  ; top of user RAM (BYTES FREE 129024)
STACKTOP EQU    X68STK+32768    ; initial SP / no-frames sentinel
PSPSTK  EQU     MEMSIZV-$700    ; PUSH/POP store, as rd-c
PSPOOL  EQU     MEMSIZV-$400
BUFLEN  EQU     256

; --- side-area geometry (identical to rd-c) ---
VHENT   EQU     512
VHMASK  EQU     $1FF
VHSHN   EQU     511
VHCLN   EQU     1023
LCENT   EQU     128
LCMASK  EQU     $7F
LCCLN   EQU     1023
LTCAP   EQU     2048
LBLENT  EQU     512
LBLMASK EQU     511
LBLCLN  EQU     2047
LBLCAP  EQU     512
LBLPRB  EQU     511
RENCAP  EQU     7000
GCLCAP  EQU     1792
PSPRESV EQU     1792
ADDRXP  EQU     $A1
WRITEMAX EQU    7
ASLOTS  EQU     8
BBASE   EQU     8
BEND    EQU     40
