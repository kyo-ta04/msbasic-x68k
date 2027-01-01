; Configuration additions -- RVM.X variant (stage 3a).
; Appended after 10-config-x68k.asm by build_x68k.py.
; The VM geometry keeps the flagship offsets, based at
; TXTTABV (129024 bytes, the same span as VMVARS..ARENAE
; on the flagship): VMVARS+0, UVSTK+$2000, UVPOOL+$2600,
; VMVSTK+$2A00, VMFORST+$4200, VMCTL/RVMFORP+$4A00,
; ARENAB+$4B00, ARENAE+$1F800.  The unit load arena is a
; dedicated 96KB .bss buffer (flagship RVM_CODE $8000..
; VMVARS).  71-rvm.asm's absolute EQUs are stripped by
; the build transform; these replace them.
        .bss
RVM_CODE DS.B   98304           ; unit load arena (96KB)
        EVEN
        .text
VMVARS  EQU     TXTTABV
UVSTK   EQU     TXTTABV+$2000
UVPOOL  EQU     TXTTABV+$2600
VMVSTK  EQU     TXTTABV+$2A00
VMFORST EQU     TXTTABV+$4200
VMCTL   EQU     TXTTABV+$4A00
RVMFORP EQU     TXTTABV+$4A00
ARENAB  EQU     TXTTABV+$4B00
ARENAE  EQU     TXTTABV+$1F800
