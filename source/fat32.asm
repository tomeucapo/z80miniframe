;;******************************************************************
;; FAT32 volume discovery and mount support.
;;
;; F32MNT scans LBA 0 as a superfloppy BPB, otherwise scans the
;; four MBR partition entries for FAT32 types 0Bh/0Ch.  It validates the
;; BPB and records the volume geometry used by the file layer.
;;
;; F32DIR lists the root directory.  F32LOAD/F32SAVE transfer a single
;; root-directory file by its 11-byte space-padded 8.3 name (FNAME),
;; from/to the RAM buffer (FPTR, FLEN bytes).  Subdirectories and LFN
;; creation are not supported; overwritten files keep their directory
;; entry and their old cluster chain is freed only after the new data
;; has been written successfully.  Both FAT copies are updated.
;;
;; Input: CF_INIT/F32MNT must have completed (F32LOAD/F32SAVE do both).
;; Return: carry clear on success; carry set and A=FAT32_ERR_* on failure.
;;******************************************************************

                include "globals.inc"
                include "cf.inc"
                include "fat32.inc"
                include "vdp.inc"

                extern CF_READ_SECTOR, CF_WRITE_SECTOR, CF_FLUSH
                extern CF_INIT, CON_PRINT, CON_PUTC, CON_NL, DIV_16_16
                extern VDPADDR
                public F32MNT
                public F32DIR
                public F32LOAD, F32LVRAM, F32SAVE, F32DEL

F32MNT::
                XOR     A
                LD      (FMONT),A
                LD      (FPLBA),A
                LD      (FPLBA+1),A
                LD      (FPLBA+2),A
                LD      (FPLBA+3),A
                LD      (CF_LBA),A
                LD      (CF_LBA+1),A
                LD      (CF_LBA+2),A
                LD      (CF_LBA+3),A
                CALL    F32IO
                RET     C

                ; A valid FAT32 BPB at sector zero is a superfloppy.
                CALL    F32ISB
                JR      Z,F32BPR

                ; Otherwise find a primary FAT32 partition in the MBR.
                LD      HL,FAT32_SECTOR_BUFFER+510
                LD      A,(HL)
                CP      $55
                JP      NZ,F32BAD
                INC     HL
                LD      A,(HL)
                CP      $AA
                JP      NZ,F32BAD

                LD      HL,FAT32_SECTOR_BUFFER+446
                LD      B,4
F32PSC:
                PUSH    BC
                PUSH    HL
                LD      DE,4
                ADD     HL,DE
                LD      A,(HL)
                CP      $0B
                JR      Z,F32PFN
                CP      $0C
                JR      Z,F32PFN
                CP      $1B
                JR      Z,F32PFN
                CP      $1C
                JR      Z,F32PFN
                POP     HL
                LD      DE,16
                ADD     HL,DE
                POP     BC
                DJNZ    F32PSC
                JP      F32BAD

F32PFN:
                INC     HL
                INC     HL
                INC     HL
                INC     HL                  ; start LBA at entry offset 8
                LD      DE,FPLBA
                LD      C,4
F32CPL:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CPL
                POP     HL                  ; discard saved entry pointer
                POP     BC
                LD      HL,FPLBA
                LD      DE,CF_LBA
                LD      C,4
F32LPL:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32LPL
                CALL    F32IO
                RET     C
                CALL    F32ISB
                JP      NZ,F32BAD
                LD      HL,FAT32_SECTOR_BUFFER+510
                LD      A,(HL)
                CP      $55
                JP      NZ,F32BAD
                INC     HL
                LD      A,(HL)
                CP      $AA
                JP      NZ,F32BAD

F32BPR:
                ; Require the FAT boot-sector signature for both layouts.
                LD      HL,FAT32_SECTOR_BUFFER+510
                LD      A,(HL)
                CP      $55
                JP      NZ,F32BAD
                INC     HL
                LD      A,(HL)
                CP      $AA
                JP      NZ,F32BAD

                ; Require 512-byte sectors, FAT32 (no FAT16 size/root table),
                ; non-zero reserved area, FAT count and sectors per cluster.
                LD      HL,FAT32_SECTOR_BUFFER+11
                LD      A,(HL)
                CP      0
                JP      NZ,F32BAD
                INC     HL
                LD      A,(HL)
                CP      2
                JP      NZ,F32BAD

                LD      HL,FAT32_SECTOR_BUFFER+17
                LD      A,(HL)
                INC     HL
                OR      (HL)
                JP      NZ,F32BAD
                LD      HL,FAT32_SECTOR_BUFFER+22
                LD      A,(HL)
                INC     HL
                OR      (HL)
                JP      NZ,F32BAD

                LD      A,(FAT32_SECTOR_BUFFER+13)
                OR      A
                JP      Z,F32BAD
                LD      (FSPC),A
                LD      B,A
                DEC     A
                AND     B
                JP      NZ,F32BAD   ; sectors/cluster must be power of 2

                LD      A,(FAT32_SECTOR_BUFFER+16)
                OR      A
                JP      Z,F32BAD
                LD      (FNFT),A
                LD      A,(FAT32_SECTOR_BUFFER+14)
                LD      B,A
                LD      A,(FAT32_SECTOR_BUFFER+15)
                OR      B
                JP      Z,F32BAD

                ; FAT start = partition start + BPB reserved sectors.
                LD      HL,FPLBA
                LD      DE,FFLBA
                LD      C,4
F32CPB:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CPB
                LD      A,(FAT32_SECTOR_BUFFER+14)
                LD      B,A
                LD      A,(FFLBA)
                ADD     A,B
                LD      (FFLBA),A
                LD      A,(FAT32_SECTOR_BUFFER+15)
                LD      B,A
                LD      A,(FFLBA+1)
                ADC     A,B
                LD      (FFLBA+1),A
                LD      A,(FFLBA+2)
                ADC     A,0
                LD      (FFLBA+2),A
                LD      A,(FFLBA+3)
                ADC     A,0
                LD      (FFLBA+3),A

                ; Save FAT32 sectors-per-FAT and root cluster.
                LD      HL,FAT32_SECTOR_BUFFER+36
                LD      DE,FFSIZE
                LD      C,4
F32CFS:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CFS
                LD      A,(FFSIZE)
                LD      B,A
                LD      A,(FFSIZE+1)
                OR      B
                LD      B,A
                LD      A,(FFSIZE+2)
                OR      B
                LD      B,A
                LD      A,(FFSIZE+3)
                OR      B
                JP      Z,F32BAD
                LD      HL,FAT32_SECTOR_BUFFER+44
                LD      DE,FROOT
                LD      C,4
F32CRT:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CRT
                LD      A,(FROOT+3)
                AND     $0F
                LD      (FROOT+3),A
                LD      A,(FROOT+1)
                LD      B,A
                LD      A,(FROOT+2)
                OR      B
                LD      B,A
                LD      A,(FROOT+3)
                OR      B
                JR      NZ,F32RCK
                LD      A,(FROOT)
                CP      2
                JP      C,F32BAD
F32RCK:

                ; Data start = FAT start + (number of FATs * FAT size).
                LD      HL,FFLBA
                LD      DE,FDLBA
                LD      C,4
F32CDB:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CDB
                LD      A,(FNFT)
                LD      (FWCNT),A
F32AFL:
                LD      A,(FDLBA)
                LD      B,A
                LD      A,(FFSIZE)
                ADD     A,B
                LD      (FDLBA),A
                LD      A,(FDLBA+1)
                LD      B,A
                LD      A,(FFSIZE+1)
                ADC     A,B
                LD      (FDLBA+1),A
                LD      A,(FDLBA+2)
                LD      B,A
                LD      A,(FFSIZE+2)
                ADC     A,B
                LD      (FDLBA+2),A
                LD      A,(FDLBA+3)
                LD      B,A
                LD      A,(FFSIZE+3)
                ADC     A,B
                LD      (FDLBA+3),A
                LD      A,(FWCNT)
                DEC     A
                LD      (FWCNT),A
                JR      NZ,F32AFL

                LD      A,1
                LD      (FMONT),A
                XOR     A
                RET

F32ISB:
                ; Z if the boot sector has the FAT32 BPB signature fields.
                LD      A,(FAT32_SECTOR_BUFFER+11)
                OR      A
                RET     NZ
                LD      A,(FAT32_SECTOR_BUFFER+12)
                CP      2
                RET     NZ
                LD      A,(FAT32_SECTOR_BUFFER+17)
                OR      A
                RET     NZ
                LD      A,(FAT32_SECTOR_BUFFER+18)
                OR      A
                RET     NZ
                LD      A,(FAT32_SECTOR_BUFFER+22)
                OR      A
                RET     NZ
                LD      A,(FAT32_SECTOR_BUFFER+23)
                OR      A
                RET

F32IO:
                LD      HL,FAT32_SECTOR_BUFFER
                LD      (CF_BUFFER),HL
                CALL    CF_READ_SECTOR
                RET     C
                XOR     A
                RET

F32BAD:
                LD      A,FAT32_ERR_FORMAT
                SCF
                RET

;; List entries in the FAT32 root directory.  This routine is called by the
;; RST $20 service dispatcher; it initializes/mounts the card if necessary.
F32DIR::
                CALL    CF_INIT
                JR      C,F32DIO
                CALL    F32MNT
                JR      C,F32DIO

                LD      HL,FROOT
                LD      DE,DCLST
                LD      C,4
F32DCP:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32DCP

                LD      HL,F32DMSG
                CALL    CON_PRINT
F32DCL:
                CALL    F32CLB
                LD      A,(FSPC)
                LD      (DSEC),A
F32DSL:
                CALL    F32DRD
                JR      C,F32DIO
                LD      HL,FAT32_SECTOR_BUFFER
                LD      (DPTR),HL
                LD      A,16
                LD      (DIDX),A
F32DEN:
                LD      HL,(DPTR)
                LD      A,(HL)
                OR      A
                JR      Z,F32DONE
                CP      $E5
                JR      Z,F32DSK
                LD      DE,11
                ADD     HL,DE
                LD      A,(HL)
                CP      $0F
                JR      Z,F32DSK
                AND     8
                JR      NZ,F32DSK
                CALL    F32DPR
F32DSK:
                LD      HL,(DPTR)
                LD      DE,32
                ADD     HL,DE
                LD      (DPTR),HL
                LD      A,(DIDX)
                DEC     A
                LD      (DIDX),A
                JR      NZ,F32DEN

                LD      A,(DSEC)
                DEC     A
                LD      (DSEC),A
                JR      Z,F32DNX
                CALL    F32INC
                JR      F32DSL

F32DNX:
                CALL    F32FAT
                JR      NC,F32DCL
                OR      A
                JR      Z,F32DONE
                JR      F32DIO

F32DONE:
                CALL    CON_NL
                XOR     A
                RET

F32DIO:
                LD      HL,F32DERR
                CALL    CON_PRINT
                CALL    CON_NL
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Read the sector at DLBA into the common sector cache.
F32DRD:
                LD      HL,DLBA
                LD      DE,CF_LBA
                LD      C,4
F32RCP:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32RCP
                JP      F32IO

F32INC:
                LD      A,(DLBA)
                INC     A
                LD      (DLBA),A
                RET     NZ
                LD      A,(DLBA+1)
                INC     A
                LD      (DLBA+1),A
                RET     NZ
                LD      A,(DLBA+2)
                INC     A
                LD      (DLBA+2),A
                RET     NZ
                LD      A,(DLBA+3)
                INC     A
                LD      (DLBA+3),A
                RET

;; DLBA = DATA_LBA + ((cluster - 2) * sectors/cluster).
F32CLB:
                LD      HL,DCLST
                LD      DE,DLBA
                LD      C,4
F32CLP:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32CLP
                LD      A,(DLBA)
                SUB     2
                LD      (DLBA),A
                LD      A,(DLBA+1)
                SBC     A,0
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                SBC     A,0
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                SBC     A,0
                LD      (DLBA+3),A

                LD      A,(FSPC)
                LD      B,0
F32SHC:
                CP      1
                JR      Z,F32SHL
                SRL     A
                INC     B
                JR      F32SHC
F32SHL:
                LD      A,B
                OR      A
                JR      Z,F32ADD
                LD      C,A
F32SH1:
                LD      A,(DLBA)
                ADD     A,A
                LD      (DLBA),A
                LD      A,(DLBA+1)
                RLA
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                RLA
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                RLA
                LD      (DLBA+3),A
                DEC     C
                JR      NZ,F32SH1
F32ADD:
                LD      A,(DLBA)
                LD      B,A
                LD      A,(FDLBA)
                ADD     A,B
                LD      (DLBA),A
                LD      A,(DLBA+1)
                LD      B,A
                LD      A,(FDLBA+1)
                ADC     A,B
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                LD      B,A
                LD      A,(FDLBA+2)
                ADC     A,B
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                LD      B,A
                LD      A,(FDLBA+3)
                ADC     A,B
                LD      (DLBA+3),A
                RET

;; Follow the current directory cluster through the first FAT.
;; Carry is set at end-of-chain or on an I/O error.
F32FAT:
                LD      HL,DCLST
                LD      DE,DWORK
                LD      C,4
F32FCP:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32FCP
                LD      B,7
F32FSR:
                LD      A,(DWORK+3)
                SRL     A
                LD      (DWORK+3),A
                LD      A,(DWORK+2)
                RR      A
                LD      (DWORK+2),A
                LD      A,(DWORK+1)
                RR      A
                LD      (DWORK+1),A
                LD      A,(DWORK)
                RR      A
                LD      (DWORK),A
                DJNZ    F32FSR

                LD      HL,FFLBA
                LD      DE,DLBA
                LD      C,4
F32FLB:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32FLB
                LD      A,(DLBA)
                LD      B,A
                LD      A,(DWORK)
                ADD     A,B
                LD      (DLBA),A
                LD      A,(DLBA+1)
                LD      B,A
                LD      A,(DWORK+1)
                ADC     A,B
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                LD      B,A
                LD      A,(DWORK+2)
                ADC     A,B
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                LD      B,A
                LD      A,(DWORK+3)
                ADC     A,B
                LD      (DLBA+3),A
                CALL    F32DRD
                JR      C,F32FCE

                LD      A,(DCLST)
                AND     $7F
                LD      L,A
                LD      H,0
                ADD     HL,HL
                ADD     HL,HL
                LD      DE,FAT32_SECTOR_BUFFER
                ADD     HL,DE
                LD      DE,DCLST
                LD      C,4
F32FCPY:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32FCPY
                LD      A,(DCLST+3)
                AND     $0F
                LD      (DCLST+3),A
                CP      $0F
                JR      NZ,F32FCK
                LD      A,(DCLST+2)
                CP      $FF
                JR      NZ,F32FCK
                LD      A,(DCLST+1)
                CP      $FF
                JR      NZ,F32FCK
                LD      A,(DCLST)
                CP      $F8
                JR      NC,F32FEOC
                CP      $F0
                JR      NC,F32FERR
F32FCK:
                ; Valid cluster is >= 2 as a 28-bit value: checking only
                ; the low byte wrongly rejects clusters 256, 257, 512, ...
                LD      A,(DCLST+1)
                OR      A
                JR      NZ,F32FCGOOD
                LD      A,(DCLST+2)
                OR      A
                JR      NZ,F32FCGOOD
                LD      A,(DCLST+3)
                OR      A
                JR      NZ,F32FCGOOD
                LD      A,(DCLST)
                CP      2
                JR      C,F32FERR
F32FCGOOD:
                LD      A,(DCLST)
                OR      A
                RET
F32FEOC:
                XOR     A
                SCF
                RET
F32FERR:
                LD      A,FAT32_ERR_CHAIN
                SCF
                RET
F32FCE:
                SCF
                RET

;;******************************************************************
;; File transfer (F32LOAD/F32SAVE) and helpers.  Root directory only.
;;******************************************************************

;; Copy 4 bytes from HL to DE.  Clobbers A,HL,DE,B.
F32CP4:
                LD      B,4
F32CP4L:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DJNZ    F32CP4L
                RET

;; Write the sector at DLBA from the common buffer (mirror of F32DRD).
F32DRW:
                LD      HL,DLBA
                LD      DE,CF_LBA
                LD      C,4
F32WRCP:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DEC     C
                JR      NZ,F32WRCP
                LD      HL,FAT32_SECTOR_BUFFER
                LD      (CF_BUFFER),HL
                CALL    CF_WRITE_SECTOR
                RET     C
                XOR     A
                RET

;; Increment FCUR (32-bit).  Clobbers A only.
F32INCFCUR:
                LD      A,(FCUR)
                INC     A
                LD      (FCUR),A
                RET     NZ
                LD      A,(FCUR+1)
                INC     A
                LD      (FCUR+1),A
                RET     NZ
                LD      A,(FCUR+2)
                INC     A
                LD      (FCUR+2),A
                RET     NZ
                LD      A,(FCUR+3)
                INC     A
                LD      (FCUR+3),A
                RET

;; Decrement DWORK (32-bit); Z set if the result is zero.  Clobbers A,B.
F32DECDW:
                LD      A,(DWORK)
                SUB     1
                LD      (DWORK),A
                JR      NC,F32DECDWZ
                LD      A,(DWORK+1)
                SUB     1
                LD      (DWORK+1),A
                JR      NC,F32DECDWZ
                LD      A,(DWORK+2)
                SUB     1
                LD      (DWORK+2),A
                JR      NC,F32DECDWZ
                LD      A,(DWORK+3)
                SUB     1
                LD      (DWORK+3),A
F32DECDWZ:
                LD      A,(DWORK)
                LD      B,A
                LD      A,(DWORK+1)
                OR      B
                LD      B,A
                LD      A,(DWORK+2)
                OR      B
                LD      B,A
                LD      A,(DWORK+3)
                OR      B
                RET

;; Z set if FPRev (previous allocated cluster) is zero.  Clobbers A,B.
F32PREVZ:
                LD      A,(FPREV)
                LD      B,A
                LD      A,(FPREV+1)
                OR      B
                LD      B,A
                LD      A,(FPREV+2)
                OR      B
                LD      B,A
                LD      A,(FPREV+3)
                OR      B
                RET

;; Carry clear if FCUR is a usable data cluster (2 <= FCUR < $0FFFFFF8).
F32CLUOK:
                LD      A,(FCUR+3)
                CP      $0F
                JR      NZ,F32CLUOKLO
                LD      A,(FCUR+2)
                CP      $FF
                JR      NZ,F32CLUOKLO
                LD      A,(FCUR+1)
                CP      $FF
                JR      NZ,F32CLUOKLO
                LD      A,(FCUR)
                CP      $F8
                JR      NC,F32CLUOKBAD
F32CLUOKLO:
                LD      A,(FCUR+1)
                OR      A
                JR      NZ,F32CLUOKGOOD
                LD      A,(FCUR+2)
                OR      A
                JR      NZ,F32CLUOKGOOD
                LD      A,(FCUR+3)
                OR      A
                JR      NZ,F32CLUOKGOOD
                LD      A,(FCUR)
                CP      2
                JR      C,F32CLUOKBAD
F32CLUOKGOOD:
                XOR     A
                RET
F32CLUOKBAD:
                SCF
                RET

;; Record the current directory slot (DLBA + DPTR offset) in
;; FDIRLBA/FDIRIDX.  Clobbers A,HL,DE.
F32RECSLOT:
                LD      HL,DLBA
                LD      DE,FDIRLBA
                CALL    F32CP4
                LD      HL,(DPTR)
                LD      DE,FAT32_SECTOR_BUFFER
                OR      A
                SBC     HL,DE
                LD      (FDIRIDX),HL
                RET

;; Search the root directory for FNAME.
;; Found: FCLST/FSIZE from the entry, slot recorded, FDIRFOUND=2.
;; Not found: FDIRFOUND=1 and slot = first deleted entry or terminator
;; (0 if the chain ended before any of those).
F32FIND:
                XOR     A
                LD      (FDIRFOUND),A
                LD      HL,FROOT
                LD      DE,DCLST
                CALL    F32CP4
F32FCLOOP:
                CALL    F32CLB
                LD      A,(FSPC)
                LD      (DSEC),A
F32FSLOOP:
                CALL    F32DRD
                JP      C,F32FIOERR
                LD      HL,FAT32_SECTOR_BUFFER
                LD      (DPTR),HL
                LD      A,16
                LD      (DIDX),A
F32FELOOP:
                LD      HL,(DPTR)
                LD      A,(HL)
                OR      A
                JP      Z,F32FENDIR
                CP      $E5
                JR      NZ,F32FATTR
                LD      A,(FDIRFOUND)
                OR      A
                JR      NZ,F32FNEXT
                CALL    F32RECSLOT
                LD      A,1
                LD      (FDIRFOUND),A
                JR      F32FNEXT
F32FATTR:
                LD      DE,11
                ADD     HL,DE
                LD      A,(HL)
                CP      $0F
                JR      Z,F32FNEXT
                AND     8
                JR      NZ,F32FNEXT
                LD      HL,(DPTR)
                LD      DE,FNAME
                LD      B,11
F32FCMPL:
                LD      A,(HL)
                LD      C,A
                LD      A,(DE)
                CP      C
                JR      NZ,F32FNEXT
                INC     HL
                INC     DE
                DJNZ    F32FCMPL
                LD      A,(HL)
                AND     $10
                JR      NZ,F32FBADNAME
                LD      HL,(DPTR)
                LD      DE,28
                ADD     HL,DE
                LD      DE,FSIZE
                CALL    F32CP4
                LD      HL,(DPTR)
                LD      DE,26
                ADD     HL,DE
                LD      A,(HL)
                LD      (FCLST),A
                INC     HL
                LD      A,(HL)
                LD      (FCLST+1),A
                LD      HL,(DPTR)
                LD      DE,20
                ADD     HL,DE
                LD      A,(HL)
                LD      (FCLST+2),A
                INC     HL
                LD      A,(HL)
                AND     $0F
                LD      (FCLST+3),A
                CALL    F32RECSLOT
                LD      A,2
                LD      (FDIRFOUND),A
                XOR     A
                RET
F32FNEXT:
                LD      HL,(DPTR)
                LD      DE,32
                ADD     HL,DE
                LD      (DPTR),HL
                LD      A,(DIDX)
                DEC     A
                LD      (DIDX),A
                JP      NZ,F32FELOOP
                LD      A,(DSEC)
                DEC     A
                LD      (DSEC),A
                JR      Z,F32FNXCLU
                CALL    F32INC
                JP      F32FSLOOP
F32FNXCLU:
                CALL    F32FAT
                JP      NC,F32FCLOOP
                OR      A
                JR      Z,F32FNOTFOUND
                SCF
                RET
F32FENDIR:
                LD      A,(FDIRFOUND)
                OR      A
                JR      NZ,F32FNOTFOUND
                CALL    F32RECSLOT
                LD      A,1
                LD      (FDIRFOUND),A
F32FNOTFOUND:
                LD      A,FAT32_ERR_NOTFOUND
                SCF
                RET
F32FBADNAME:
                LD      A,FAT32_ERR_RANGE
                SCF
                RET
F32FIOERR:
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Set the FAT entry of cluster DWORK to FFATV (masked to 28 bits) in
;; every FAT copy.  Clobbers DWORK, DLBA, FFATOF, FFATCNT and the buffer.
F32FATSET:
                LD      A,(DWORK)
                AND     $7F
                LD      L,A
                LD      H,0
                ADD     HL,HL
                ADD     HL,HL
                LD      (FFATOF),HL
                LD      HL,FFLBA
                LD      DE,DLBA
                CALL    F32CP4
                LD      B,7
F32FSHR:
                LD      A,(DWORK+3)
                SRL     A
                LD      (DWORK+3),A
                LD      A,(DWORK+2)
                RR      A
                LD      (DWORK+2),A
                LD      A,(DWORK+1)
                RR      A
                LD      (DWORK+1),A
                LD      A,(DWORK)
                RR      A
                LD      (DWORK),A
                DJNZ    F32FSHR
                LD      A,(DLBA)
                LD      B,A
                LD      A,(DWORK)
                ADD     A,B
                LD      (DLBA),A
                LD      A,(DLBA+1)
                LD      B,A
                LD      A,(DWORK+1)
                ADC     A,B
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                LD      B,A
                LD      A,(DWORK+2)
                ADC     A,B
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                LD      B,A
                LD      A,(DWORK+3)
                ADC     A,B
                LD      (DLBA+3),A
                LD      A,(FNFT)
                LD      (FFATCNT),A
F32FSCOPY:
                CALL    F32DRD
                RET     C
                LD      HL,(FFATOF)
                LD      DE,FAT32_SECTOR_BUFFER
                ADD     HL,DE
                LD      A,(FFATV)
                LD      (HL),A
                INC     HL
                LD      A,(FFATV+1)
                LD      (HL),A
                INC     HL
                LD      A,(FFATV+2)
                LD      (HL),A
                INC     HL
                LD      A,(FFATV+3)
                AND     $0F
                LD      (HL),A
                CALL    F32DRW
                RET     C
                LD      A,(FFATCNT)
                DEC     A
                LD      (FFATCNT),A
                JR      Z,F32FSDONE
                LD      A,(DLBA)
                LD      B,A
                LD      A,(FFSIZE)
                ADD     A,B
                LD      (DLBA),A
                LD      A,(DLBA+1)
                LD      B,A
                LD      A,(FFSIZE+1)
                ADC     A,B
                LD      (DLBA+1),A
                LD      A,(DLBA+2)
                LD      B,A
                LD      A,(FFSIZE+2)
                ADC     A,B
                LD      (DLBA+2),A
                LD      A,(DLBA+3)
                LD      B,A
                LD      A,(FFSIZE+3)
                ADC     A,B
                LD      (DLBA+3),A
                JR      F32FSCOPY
F32FSDONE:
                XOR     A
                RET

;; Free the cluster chain starting at FCUR (entries set to 0 in all
;; FATs).  The next cluster is read before each entry is cleared.
F32FREECHAIN:
F32FREENEXT:
                CALL    F32CLUOK
                JR      C,F32FREEDONE
                LD      HL,FCUR
                LD      DE,DCLST
                CALL    F32CP4
                CALL    F32FAT
                PUSH    AF
                XOR     A
                LD      (FFATV),A
                LD      (FFATV+1),A
                LD      (FFATV+2),A
                LD      (FFATV+3),A
                LD      HL,FCUR
                LD      DE,DWORK
                CALL    F32CP4
                CALL    F32FATSET
                JR      C,F32FREEFAIL1
                POP     AF
                JR      C,F32FREEFATERR
                LD      HL,DCLST
                LD      DE,FCUR
                CALL    F32CP4
                JR      F32FREENEXT
F32FREEFATERR:
                OR      A
                JR      Z,F32FREEDONE
                SCF
                RET
F32FREEFAIL1:
                POP     AF
                SCF
                RET
F32FREEDONE:
                XOR     A
                RET

;; Compute FSIZE = highest valid cluster number (total clusters + 1)
;; from the BPB of the mounted volume.  Used as the allocation bound.
F32SETLIMIT:
                LD      HL,FPLBA
                LD      DE,DLBA
                CALL    F32CP4
                CALL    F32DRD
                JP      C,F32SLIOERR
                LD      HL,FAT32_SECTOR_BUFFER+32
                LD      DE,DWORK
                CALL    F32CP4
                LD      A,(FDLBA)
                LD      C,A
                LD      A,(DWORK)
                SUB     C
                LD      (DWORK),A
                LD      A,(FDLBA+1)
                LD      C,A
                LD      A,(DWORK+1)
                SBC     A,C
                LD      (DWORK+1),A
                LD      A,(FDLBA+2)
                LD      C,A
                LD      A,(DWORK+2)
                SBC     A,C
                LD      (DWORK+2),A
                LD      A,(FDLBA+3)
                LD      C,A
                LD      A,(DWORK+3)
                SBC     A,C
                LD      (DWORK+3),A
                LD      A,(FPLBA)
                LD      C,A
                LD      A,(DWORK)
                ADD     A,C
                LD      (DWORK),A
                LD      A,(FPLBA+1)
                LD      C,A
                LD      A,(DWORK+1)
                ADC     A,C
                LD      (DWORK+1),A
                LD      A,(FPLBA+2)
                LD      C,A
                LD      A,(DWORK+2)
                ADC     A,C
                LD      (DWORK+2),A
                LD      A,(FPLBA+3)
                LD      C,A
                LD      A,(DWORK+3)
                ADC     A,C
                LD      (DWORK+3),A
                LD      A,(FSPC)
                LD      B,0
F32SLCNT:
                CP      1
                JR      Z,F32SLDONE1
                SRL     A
                INC     B
                JR      F32SLCNT
F32SLDONE1:
                LD      A,B
                OR      A
                JR      Z,F32SLSTORE
                LD      C,A
F32SLSHIFT:
                LD      A,(DWORK+3)
                SRL     A
                LD      (DWORK+3),A
                LD      A,(DWORK+2)
                RR      A
                LD      (DWORK+2),A
                LD      A,(DWORK+1)
                RR      A
                LD      (DWORK+1),A
                LD      A,(DWORK)
                RR      A
                LD      (DWORK),A
                DEC     C
                JR      NZ,F32SLSHIFT
F32SLSTORE:
                LD      HL,DWORK
                LD      DE,FSIZE
                CALL    F32CP4
                LD      A,(FSIZE)
                INC     A
                LD      (FSIZE),A
                JR      NZ,F32SLRET
                LD      A,(FSIZE+1)
                INC     A
                LD      (FSIZE+1),A
                JR      NZ,F32SLRET
                LD      A,(FSIZE+2)
                INC     A
                LD      (FSIZE+2),A
                JR      NZ,F32SLRET
                LD      A,(FSIZE+3)
                INC     A
                LD      (FSIZE+3),A
F32SLRET:
                XOR     A
                RET
F32SLIOERR:
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Find a free cluster.  FSIZE must hold the highest valid cluster
;; (see F32SETLIMIT).  Returns DCLST = free cluster, carry clear.
F32FINDREE:
                LD      A,2
                LD      (FCUR),A
                XOR     A
                LD      (FCUR+1),A
                LD      (FCUR+2),A
                LD      (FCUR+3),A
                LD      HL,FFSIZE
                LD      DE,DWORK
                CALL    F32CP4
                LD      HL,FFLBA
                LD      DE,DLBA
                CALL    F32CP4
F32FRSEC:
                CALL    F32DRD
                JP      C,F32FRIOERR
                LD      A,(FCUR)
                AND     $7F
                LD      L,A
                LD      H,0
                ADD     HL,HL
                ADD     HL,HL
                LD      DE,FAT32_SECTOR_BUFFER
                ADD     HL,DE
                LD      A,(FCUR)
                AND     $7F
                LD      C,A
                LD      A,128
                SUB     C
                LD      B,A
F32FRENT:
                PUSH    HL
                LD      A,(HL)
                OR      A
                JR      NZ,F32FRNF
                INC     HL
                LD      A,(HL)
                OR      A
                JR      NZ,F32FRNF
                INC     HL
                LD      A,(HL)
                OR      A
                JR      NZ,F32FRNF
                INC     HL
                LD      A,(HL)
                AND     $0F
                JR      NZ,F32FRNF
                PUSH    BC
                LD      A,(FSIZE+3)
                LD      C,A
                LD      A,(FCUR+3)
                CP      C
                JR      C,F32FRBVALID
                JR      NZ,F32FRBBAD
                LD      A,(FSIZE+2)
                LD      C,A
                LD      A,(FCUR+2)
                CP      C
                JR      C,F32FRBVALID
                JR      NZ,F32FRBBAD
                LD      A,(FSIZE+1)
                LD      C,A
                LD      A,(FCUR+1)
                CP      C
                JR      C,F32FRBVALID
                JR      NZ,F32FRBBAD
                LD      A,(FSIZE)
                LD      C,A
                LD      A,(FCUR)
                CP      C
                JR      C,F32FRBVALID
                JR      NZ,F32FRBBAD
F32FRBVALID:
                POP     BC
                JR      F32FRFOUND
F32FRBBAD:
                POP     BC
                JR      F32FRNF
F32FRFOUND:
                POP     HL
                LD      HL,FCUR
                LD      DE,DCLST
                CALL    F32CP4
                XOR     A
                RET
F32FRNF:
                POP     HL
                LD      DE,4
                ADD     HL,DE
                CALL    F32INCFCUR
                DJNZ    F32FRENT
                CALL    F32DECDW
                JR      Z,F32FRFULL
                CALL    F32INC
                JP      F32FRSEC
F32FRFULL:
                LD      A,FAT32_ERR_FULL
                SCF
                RET
F32FRIOERR:
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Fill the sector buffer with min(512,FREM) bytes from (FPTR),
;; zero-padding the tail.  Advances FPTR, decreases FREM.
F32FILLSEC:
                LD      HL,(FREM)
                LD      A,H
                CP      2
                JR      NC,F32FF512
                LD      B,H
                LD      C,L
                JR      F32FFCOPY
F32FF512:
                LD      BC,512
F32FFCOPY:
                PUSH    BC
                LD      HL,(FPTR)
                LD      DE,FAT32_SECTOR_BUFFER
                LDIR
                LD      (FPTR),HL
                POP     BC
                LD      HL,(FREM)
                OR      A
                SBC     HL,BC
                LD      (FREM),HL
                LD      HL,512
                OR      A
                SBC     HL,BC
                LD      D,H
                LD      E,L
                LD      HL,FAT32_SECTOR_BUFFER
                ADD     HL,BC
F32FFPAD:
                LD      A,D
                OR      E
                JR      Z,F32FFRET
                XOR     A
                LD      (HL),A
                INC     HL
                DEC     DE
                JR      F32FFPAD
F32FFRET:
                RET

;; Write the directory entry at FDIRLBA/FDIRIDX from FNAME, FCLST
;; (first cluster, 0 for an empty file) and FLEN (file size).
F32DIRENTRY:
                LD      HL,FDIRLBA
                LD      DE,DLBA
                CALL    F32CP4
                CALL    F32DRD
                RET     C
                LD      HL,(FDIRIDX)
                LD      DE,FAT32_SECTOR_BUFFER
                ADD     HL,DE
                LD      (DPTR),HL
                LD      B,32
                XOR     A
F32DEZERO:
                LD      (HL),A
                INC     HL
                DJNZ    F32DEZERO
                LD      HL,(DPTR)
                LD      DE,FNAME
                LD      B,11
F32DENAME:
                LD      A,(DE)
                LD      (HL),A
                INC     HL
                INC     DE
                DJNZ    F32DENAME
                LD      HL,(DPTR)
                LD      DE,11
                ADD     HL,DE
                LD      (HL),$20
                LD      HL,(DPTR)
                LD      DE,16
                ADD     HL,DE
                LD      (HL),$21
                INC     HL
                LD      (HL),$58
                INC     HL
                LD      (HL),$21
                INC     HL
                LD      (HL),$58
                LD      HL,(DPTR)
                LD      DE,24
                ADD     HL,DE
                LD      (HL),$21
                INC     HL
                LD      (HL),$58
                LD      HL,(DPTR)
                LD      DE,20
                ADD     HL,DE
                LD      A,(FCLST+2)
                LD      (HL),A
                INC     HL
                LD      A,(FCLST+3)
                AND     $0F
                LD      (HL),A
                LD      HL,(DPTR)
                LD      DE,26
                ADD     HL,DE
                LD      A,(FCLST)
                LD      (HL),A
                INC     HL
                LD      A,(FCLST+1)
                LD      (HL),A
                INC     HL
                LD      A,(FLEN)
                LD      (HL),A
                INC     HL
                LD      A,(FLEN+1)
                LD      (HL),A
                INC     HL
                XOR     A
                LD      (HL),A
                INC     HL
                LD      (HL),A
                LD      HL,FDIRLBA
                LD      DE,DLBA
                CALL    F32CP4
                CALL    F32DRW
                RET     C
                XOR     A
                RET

;; Free the partially written new chain of a failed SAVE (FCLST).
F32SCLEANUP:
                CALL    F32PREVZ
                RET     Z
                LD      HL,FCLST
                LD      DE,FCUR
                CALL    F32CP4
                CALL    F32FREECHAIN
                CALL    CF_FLUSH
                RET

;; On entry A holds the error to return; frees the new chain first.
F32SFAIL:
                PUSH    AF
                CALL    F32SCLEANUP
                POP     AF
                SCF
                RET

;; Load the root file FNAME into (FPTR); FLEN is the buffer capacity
;; on entry and the actual byte count on return. F32LVRAM (the
;; F32LOADVRAM entry point; short name for the --rel7 symbol limit) shares
;; this core (FVRAM flag): same mount/find/cluster walk, but each
;; sector read into the $FE00 buffer is streamed to VDP_DATA instead
;; of LDIRed to RAM, the VDP write address starts at $0000 and jumps
;; to $2000 once 6144 bytes (half the file) are out, and the RAM
;; path's sector re-read verification is skipped (there is no RAM
;; copy to compare against; CF read errors still abort via F32DRD).
;; VRAM mode requires FSIZE == 12288 exactly. The RAM path only gains
;; a flag test (FVRAM=0) at the points marked below; its copy,
;; verify/retry and advance code is byte-for-byte the original.
F32LVRAM::
                LD      A,1
                LD      (FVRAM),A
                JR      F32LCOMMON
F32LOAD::
                XOR     A
                LD      (FVRAM),A
F32LCOMMON:
                CALL    CF_INIT
                JP      C,F32LERRIO
                CALL    F32MNT
                RET     C
                CALL    F32FIND
                RET     C
                LD      A,(FSIZE+2)
                OR      A
                JR      NZ,F32LRANGE
                LD      A,(FSIZE+3)
                OR      A
                JR      NZ,F32LRANGE
                LD      HL,(FSIZE)
                LD      DE,(FLEN)
                OR      A
                SBC     HL,DE
                JR      C,F32LSIZEOK
                JR      Z,F32LSIZEOK
                JR      F32LRANGE
F32LRANGE:
                LD      A,FAT32_ERR_RANGE
                SCF
                RET
F32LSIZEOK:
                LD      A,(FVRAM)       ; VRAM: file must be exactly 12288 bytes
                OR      A
                JR      Z,F32LVOK
                LD      HL,(FSIZE)
                LD      DE,$3000
                OR      A
                SBC     HL,DE
                JR      NZ,F32LRANGE
F32LVOK:
                LD      HL,(FSIZE)
                LD      (FREM),HL
                LD      HL,FCLST
                LD      DE,FCUR
                CALL    F32CP4
                LD      HL,(FREM)
                LD      A,H
                OR      L
                JP      Z,F32LDONE
                CALL    F32CLUOK
                JP      C,F32LCHAIN
                LD      A,(FVRAM)       ; VRAM: write address starts at $0000
                OR      A
                JR      Z,F32LCLU
                LD      HL,0
                CALL    VDPADDR
F32LCLU:
                LD      HL,FCUR
                LD      DE,DCLST
                CALL    F32CP4
                CALL    F32CLB
                LD      A,(FSPC)
                LD      (FSECT),A
F32LSEC:
                LD      HL,(FPTR)
                LD      (DWORK),HL      ; sector dest (DWORK is free here)
                LD      A,16
                LD      (DWORK+2),A     ; read attempts left
F32LREAD:
                LD      HL,(DWORK)
                LD      (FPTR),HL
                CALL    F32DRD
                JP      C,F32LERRIO
                LD      HL,(FREM)
                LD      A,H
                CP      2
                JR      NC,F32L512
                LD      B,H
                LD      C,L
                JR      F32LCOPY
F32L512:
                LD      BC,512
F32LCOPY:
                LD      A,(FVRAM)
                OR      A
                JR      Z,F32LRAMCP     ; RAM: original copy + verify below
                PUSH    BC              ; chunk size for F32LADV
                LD      D,B
                LD      E,C             ; DE = chunk counter
                LD      HL,FAT32_SECTOR_BUFFER
                LD      BC,VDP_DATA
F32LVLOOP:
                LD      A,(HL)
                INC     HL
                OUT     (C),A           ; TMS9918 auto-increments VRAM addr
                DEC     DE
                LD      A,D
                OR      E
                JR      NZ,F32LVLOOP
                POP     BC
                JP      F32LADV         ; same advance (FREM/cluster) as RAM
F32LRAMCP:
                PUSH    BC
                LD      HL,FAT32_SECTOR_BUFFER
                LD      DE,(FPTR)
                LDIR
                POP     BC
                PUSH    BC
                CALL    F32DRD          ; re-read the sector to verify it
                POP     BC
                JP      C,F32LERRIO
                PUSH    BC              ; chunk size across the compare
                LD      HL,FAT32_SECTOR_BUFFER
                LD      A,(DWORK)
                LD      E,A
                LD      A,(DWORK+1)
                LD      D,A
F32LVLP:
                LD      A,(DE)
                CP      (HL)
                JR      NZ,F32LRETRY
                INC     HL
                INC     DE
                DEC     BC
                LD      A,B
                OR      C
                JR      NZ,F32LVLP
                POP     BC              ; verified clean
                JR      F32LADV
F32LRETRY:
                POP     BC
                LD      A,(DWORK+2)
                DEC     A
                LD      (DWORK+2),A
                JR      NZ,F32LREAD
                LD      A,FAT32_ERR_IO
                SCF
                RET
F32LADV:
                LD      HL,(DWORK)
                ADD     HL,BC
                LD      (FPTR),HL
                LD      HL,(FREM)
                OR      A
                SBC     HL,BC
                LD      (FREM),HL
                LD      A,H
                OR      L
                JR      Z,F32LDONE
                LD      A,(FVRAM)       ; VRAM: halfway ($1800 left) -> colours at $2000
                OR      A
                JR      Z,F32LADV1
                LD      A,H
                CP      $18
                JR      NZ,F32LADV1
                LD      A,L
                OR      A
                JR      NZ,F32LADV1
                LD      HL,$2000
                CALL    VDPADDR
F32LADV1:
                LD      A,(FSECT)
                DEC     A
                LD      (FSECT),A
                JR      Z,F32LNEXT
                CALL    F32INC
                JP      F32LSEC
F32LNEXT:
                LD      HL,FCUR
                LD      DE,DCLST
                CALL    F32CP4
                CALL    F32FAT
                JR      NC,F32LUPDATE
                OR      A
                JR      Z,F32LCHAIN
                SCF
                RET
F32LUPDATE:
                LD      HL,DCLST
                LD      DE,FCUR
                CALL    F32CP4
                JP      F32LCLU
F32LDONE:
                LD      A,(FVRAM)       ; VRAM success flag for BASIC (RST $20 drops carry/A)
                OR      A
                JR      Z,F32LDRET
                LD      A,2
                LD      (FDIRFOUND),A
F32LDRET:
                LD      HL,(FSIZE)
                LD      (FLEN),HL
                XOR     A
                RET
F32LCHAIN:
                LD      A,FAT32_ERR_CHAIN
                SCF
                RET
F32LERRIO:
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Save FLEN bytes from (FPTR) as root file FNAME, overwriting any
;; existing file of the same name.  The old chain is freed only
;; after the new data is fully written (commit step below).
F32SAVE::
                CALL    CF_INIT
                JP      C,F32SIOERR
                CALL    F32MNT
                RET     C
                XOR     A
                LD      (FDIRFOUND),A
                CALL    F32FIND
                JR      NC,F32SFOUND
                CP      FAT32_ERR_NOTFOUND
                JP      NZ,F32SFAILAC
                LD      A,(FDIRFOUND)
                OR      A
                JP      Z,F32SFULLERR
                XOR     A
                LD      (FOLDCLU),A
                LD      (FOLDCLU+1),A
                LD      (FOLDCLU+2),A
                LD      (FOLDCLU+3),A
                JR      F32SNEW
F32SFOUND:
                LD      HL,FCLST
                LD      DE,FOLDCLU
                CALL    F32CP4
F32SNEW:
                CALL    F32SETLIMIT
                RET     C
                LD      HL,(FLEN)
                LD      (FREM),HL
                XOR     A
                LD      (FCLST),A
                LD      (FCLST+1),A
                LD      (FCLST+2),A
                LD      (FCLST+3),A
                LD      (FPREV),A
                LD      (FPREV+1),A
                LD      (FPREV+2),A
                LD      (FPREV+3),A
                LD      HL,0
                LD      (FNEED),HL
                LD      HL,(FLEN)
                LD      A,H
                OR      L
                JP      Z,F32SALLOC
                LD      A,(FSPC)
                CP      128
                JR      NC,F32SNEED1
                LD      L,A
                LD      H,0
                LD      B,9
F32SSH9:
                ADD     HL,HL
                DJNZ    F32SSH9
                LD      B,H
                LD      C,L
                LD      HL,(FLEN)
F32SCOUNT:
                LD      A,H
                OR      L
                JP      Z,F32SALLOC
                OR      A
                SBC     HL,BC
                JR      C,F32SCLAST
                PUSH    HL
                LD      HL,(FNEED)
                INC     HL
                LD      (FNEED),HL
                POP     HL
                JR      F32SCOUNT
F32SCLAST:
                LD      HL,(FNEED)
                INC     HL
                LD      (FNEED),HL
                JR      F32SALLOC
F32SNEED1:
                LD      HL,1
                LD      (FNEED),HL
F32SALLOC:
                LD      HL,(FNEED)
                LD      A,H
                OR      L
                JP      Z,F32SCOMMIT
                CALL    F32FINDREE
                JP      C,F32SFAIL
                LD      HL,DCLST
                LD      DE,FCUR
                CALL    F32CP4
                CALL    F32PREVZ
                JR      NZ,F32SLINK
                LD      HL,FCUR
                LD      DE,FCLST
                CALL    F32CP4
                JR      F32SMARK
F32SLINK:
                LD      HL,FCUR
                LD      DE,FFATV
                CALL    F32CP4
                LD      HL,FPREV
                LD      DE,DWORK
                CALL    F32CP4
                CALL    F32FATSET
                JP      C,F32SFAIL
F32SMARK:
                LD      A,$FF
                LD      (FFATV),A
                LD      (FFATV+1),A
                LD      (FFATV+2),A
                LD      A,$0F
                LD      (FFATV+3),A
                LD      HL,FCUR
                LD      DE,DWORK
                CALL    F32CP4
                CALL    F32FATSET
                JP      C,F32SFAIL
                LD      HL,FCUR
                LD      DE,DCLST
                CALL    F32CP4
                CALL    F32CLB
                LD      A,(FSPC)
                LD      (FSECT),A
F32SSDSEC:
                LD      HL,(FREM)
                LD      A,H
                OR      L
                JR      Z,F32SCLUSDONE
                CALL    F32FILLSEC
                CALL    F32DRW
                JP      C,F32SFAIL
                LD      HL,(FREM)
                LD      A,H
                OR      L
                JR      Z,F32SCLUSDONE
                LD      A,(FSECT)
                DEC     A
                LD      (FSECT),A
                JR      Z,F32SCLUSDONE
                CALL    F32INC
                JR      F32SSDSEC
F32SCLUSDONE:
                LD      HL,FCUR
                LD      DE,FPREV
                CALL    F32CP4
                LD      HL,(FNEED)
                DEC     HL
                LD      (FNEED),HL
                JP      F32SALLOC
F32SCOMMIT:
                LD      HL,FOLDCLU
                LD      DE,FCUR
                CALL    F32CP4
                CALL    F32FREECHAIN
                JP      C,F32SFAIL
                CALL    F32DIRENTRY
                JP      C,F32SFAIL
                CALL    CF_FLUSH    ; best effort: ignore result (cards
                XOR     A           ; without a write cache may abort it)
                RET
F32SFAILAC:
                SCF
                RET
F32SFULLERR:
                LD      A,FAT32_ERR_FULL
                SCF
                RET
F32SIOERR:
                LD      A,FAT32_ERR_IO
                SCF
                RET

;; Delete the root file FNAME: mark its entry $E5 and rewrite the
;; directory sector first (as SAVE does when overwriting), then free
;; its cluster chain in every FAT.  A power loss in between can leak
;; clusters, but never leaves a visible entry pointing at freed
;; clusters.  On exit FDIRFOUND=2 on success, 0 on any error (the
;; RST $20 trampoline restores AF, so BASIC cannot rely on carry/A).
F32DEL::
                CALL    CF_INIT
                JR      C,F32DELFAIL
                CALL    F32MNT
                JR      C,F32DELFAIL
                CALL    F32FIND
                JR      C,F32DELFAIL
                LD      HL,FDIRLBA
                LD      DE,DLBA
                CALL    F32CP4
                CALL    F32DRD
                JR      C,F32DELFAILIO
                LD      HL,(FDIRIDX)
                LD      DE,FAT32_SECTOR_BUFFER
                ADD     HL,DE
                LD      (HL),$E5        ; Mark the entry deleted
                CALL    F32DRW
                JR      C,F32DELFAILIO
                CALL    CF_FLUSH        ; Best effort, as at the end of SAVE
                LD      HL,FCLST
                LD      DE,FCUR
                CALL    F32CP4
                CALL    F32FREECHAIN
                JR      C,F32DELFAILIO
                CALL    CF_FLUSH        ; Best effort, as at the end of SAVE
                LD      A,2
                LD      (FDIRFOUND),A
                XOR     A
                RET
F32DELFAILIO:
                LD      A,FAT32_ERR_IO
F32DELFAIL:
                PUSH    AF
                XOR     A
                LD      (FDIRFOUND),A
                POP     AF
                SCF
                RET

;; Print a single 8.3 name.  The directory entry pointer is in DPTR.
F32DPR:
                LD      HL,(DPTR)
                LD      DE,DNAME
                LD      B,8
F32DBA:
                LD      A,(HL)
                LD      (DE),A
                INC     HL
                INC     DE
                DJNZ    F32DBA
                LD      HL,DNAME+7
                LD      B,8
F32DTR:
                LD      A,(HL)
                CP      ' '
                JR      NZ,F32DBT
                DEC     HL
                DJNZ    F32DTR
                LD      HL,DNAME
                JR      F32DBZ
F32DBT:
                INC     HL
F32DBZ:
                LD      (HL),0
                LD      A,(DPTR)
                ; Extension starts at directory-entry byte 8.
                LD      HL,(DPTR)
                LD      DE,8
                ADD     HL,DE
                LD      A,(HL)
                CP      ' '
                JR      Z,F32DOUT
                LD      HL,DNAME
F32DLN:
                LD      A,(HL)
                OR      A
                JR      Z,F32DDOT
                INC     HL
                JR      F32DLN
F32DDOT:
                LD      (HL),'.'
                INC     HL
                PUSH    HL
                LD      HL,(DPTR)
                LD      DE,8
                ADD     HL,DE
                EX      DE,HL
                POP     HL
                LD      B,3
F32DEX:
                LD      A,(DE)
                LD      (HL),A
                INC     DE
                INC     HL
                DJNZ    F32DEX
                LD      (HL),0
F32DOUT:
                LD      HL,DNAME
                CALL    CON_PRINT
                LD      HL,F32DSPC
                CALL    CON_PRINT
                LD      HL,(DPTR)       ; Entry byte 28: file size (32-bit LE)
                LD      DE,28
                ADD     HL,DE
                LD      DE,FSIZE
                CALL    F32CP4
                CALL    F32DPRSIZE
                CALL    CON_NL
                RET

;; Print FSIZE as unsigned decimal (no leading zeros, "0" for empty).
;; FSIZE is divided in place by 10, most significant byte first: each
;; step divides rem*256+byte (< 2560) with DIV_16_16. Digits are pushed
;; on the stack and printed back in order. Clobbers A,B,C,D,E,H,L.
F32DPRSIZE:
                XOR     A
                LD      (DSZCNT),A
F32DSZ_DIG:
                XOR     A
                LD      (DSZREM),A      ; Remainder starts at 0
                LD      A,4
                LD      (DSZIDX),A
                LD      HL,FSIZE+3
F32DSZ_BYTE:
                LD      A,(DSZREM)      ; Dividend AC = rem*256 + byte
                LD      C,(HL)
                PUSH    HL              ; DIV_16_16 destroys HL
                LD      DE,10
                CALL    DIV_16_16       ; AC = quotient (<256), HL = remainder
                LD      A,L             ; Remainder digit: save it BEFORE
                LD      (DSZREM),A      ; POP HL restores the byte pointer
                POP     HL
                LD      (HL),C          ; Quotient byte back in place
                DEC     HL
                LD      A,(DSZIDX)
                DEC     A
                LD      (DSZIDX),A
                JR      NZ,F32DSZ_BYTE
                LD      A,(DSZREM)
                ADD     A,'0'
                PUSH    AF
                LD      A,(DSZCNT)
                INC     A
                LD      (DSZCNT),A
                LD      HL,FSIZE        ; Value divided down to zero yet?
                LD      A,(HL)
                INC     HL
                OR      (HL)
                INC     HL
                OR      (HL)
                INC     HL
                OR      (HL)
                JR      NZ,F32DSZ_DIG
                LD      A,(DSZCNT)      ; At least one digit (the 0 above)
                LD      B,A
F32DSZ_OUT:
                POP     AF
                PUSH    BC              ; CON_PUTC may clobber B
                CALL    CON_PUTC
                POP     BC
                DJNZ    F32DSZ_OUT
                RET

F32DSPC:
                .BYTE   "  ",0

F32DMSG:
                .BYTE   CR,LF,"Root directory:",CR,LF,0
F32DERR:
                .BYTE   CR,LF,"FAT32 read/mount error",0

                .END
