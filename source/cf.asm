;;******************************************************************
;; CompactFlash (IDE task-file) routines
;;
;; API:
;;   CF_INIT         Configure the card for 8-bit PIO transfers.
;;   CF_READ_SECTOR  Read one 512-byte sector.
;;   CF_WRITE_SECTOR Write one 512-byte sector.
;;
;; Before a read/write, set CF_LBA (four-byte little-endian LBA28) and
;; CF_BUFFER (two-byte little-endian RAM pointer) in globals.inc.
;; Carry is clear on success. On error, carry is set and A contains the
;; ATA status byte, or CF_ERR_TIMEOUT / CF_ERR_LBA for local errors.
;; AF, BC, DE and HL are clobbered. The caller must provide a contiguous
;; 512-byte buffer and call CF_INIT before the first data transfer.
;;******************************************************************

                include "globals.inc"
                include "cf.inc"

                public CF_INIT, CF_READ_SECTOR, CF_WRITE_SECTOR, CF_FLUSH

CF_INIT::
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                ; No status check here: a previous command may have
                ; left ERR set (e.g. an aborted FLUSH CACHE on cards
                ; without one).  That stale error is cleared by the
                ; SET FEATURES below, which is checked.

                ; Select master in LBA mode.
                LD      A,$E0
                LD      BC,CF_DEVICE
                OUT     (C),A
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                CALL    CF_CHECK_STATUS
                RET     C

                ; CompactFlash SET FEATURES: enable 8-bit data transfers.
                LD      A,CF_FEATURE_8BIT
                LD      BC,CF_FEATURES
                OUT     (C),A
                XOR     A
                LD      BC,CF_SECTOR_COUNT
                OUT     (C),A
                LD      A,CF_CMD_SET_FEAT
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                JP      CF_CHECK_STATUS

CF_READ_SECTOR::
                CALL    CF_PREPARE_SECTOR
                RET     C
                LD      A,CF_CMD_READ
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_DRQ
                RET     C

                LD      HL,(CF_BUFFER)
                LD      BC,CF_DATA      ; B=0 port high, C=data port
                LD      D,0             ; 256 bytes
CF_READ_BLOCK_1:
                LD      B,0           ; poll DRQ before every byte (bounded):
CF_RDRQ1:       LD      C,CF_STATUS   ; blind back-to-back reads lose bytes
                IN      A,(C)         ; on some cards (observed on FF bytes)
                BIT     3,A
                JR      NZ,CF_RDATA1
                DJNZ    CF_RDRQ1
CF_RDATA1:      LD      C,CF_DATA
                IN      A,(C)
                LD      (HL),A
                INC     HL
                DEC     D
                JR      NZ,CF_READ_BLOCK_1
                LD      D,0
CF_READ_BLOCK_2:
                LD      B,0
CF_RDRQ2:       LD      C,CF_STATUS
                IN      A,(C)
                BIT     3,A
                JR      NZ,CF_RDATA2
                DJNZ    CF_RDRQ2
CF_RDATA2:      LD      C,CF_DATA
                IN      A,(C)
                LD      (HL),A
                INC     HL
                DEC     D
                JR      NZ,CF_READ_BLOCK_2

                CALL    CF_WAIT_NOT_BUSY
                RET     C
                JP      CF_CHECK_STATUS

CF_WRITE_SECTOR::
                CALL    CF_PREPARE_SECTOR
                RET     C
                LD      A,CF_CMD_WRITE
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_DRQ
                RET     C

                LD      HL,(CF_BUFFER)
                LD      BC,CF_DATA      ; B=0 port high, C=data port
                LD      D,0             ; 256 bytes
CF_WRITE_BLOCK_1:
                LD      B,0           ; poll DRQ before every byte, as in read
CF_WDRQ1:       LD      C,CF_STATUS
                IN      A,(C)
                BIT     3,A
                JR      NZ,CF_WDATA1
                DJNZ    CF_WDRQ1
CF_WDATA1:      LD      C,CF_DATA
                LD      A,(HL)
                OUT     (C),A
                INC     HL
                DEC     D
                JR      NZ,CF_WRITE_BLOCK_1
                LD      D,0
CF_WRITE_BLOCK_2:
                LD      B,0
CF_WDRQ2:       LD      C,CF_STATUS
                IN      A,(C)
                BIT     3,A
                JR      NZ,CF_WDATA2
                DJNZ    CF_WDRQ2
CF_WDATA2:      LD      C,CF_DATA
                LD      A,(HL)
                OUT     (C),A
                INC     HL
                DEC     D
                JR      NZ,CF_WRITE_BLOCK_2

                CALL    CF_WAIT_NOT_BUSY
                RET     C
                JP      CF_CHECK_STATUS

; Flush the device write cache to media (ATA FLUSH CACHE $E7).  Call
; after a series of sector writes before removing power/the card, so
; FAT/directory updates cannot be lost or reordered by the cache.
CF_FLUSH::
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                CALL    CF_CHECK_STATUS
                RET     C
                LD      A,CF_CMD_FLUSH
                LD      BC,CF_COMMAND
                OUT     (C),A
                LD      HL,20             ; flush can keep BSY asserted
CF_FLUSHWAIT:                           ; for seconds on some cards:
                CALL    CF_WAIT_NOT_BUSY  ; retry the bounded poll
                JR      NC,CF_FLUSHCHK    ; (HL is preserved by the poll)
                DEC     HL
                LD      A,H
                OR      L
                JR      NZ,CF_FLUSHWAIT
                SCF
                RET
CF_FLUSHCHK:
                JP      CF_CHECK_STATUS

; Validate LBA28, wait for the device, select the addressed sector and
; program a one-sector transfer.
CF_PREPARE_SECTOR:
                LD      A,(CF_LBA+3)
                AND     $F0
                JR      Z,CF_LBA_VALID
                LD      A,CF_ERR_LBA
                SCF
                RET

CF_LBA_VALID:
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                CALL    CF_CHECK_STATUS
                RET     C

                LD      A,(CF_LBA+3)
                AND     $0F
                OR      $E0
                LD      BC,CF_DEVICE
                OUT     (C),A
                CALL    CF_WAIT_NOT_BUSY
                RET     C
                CALL    CF_CHECK_STATUS
                RET     C

                LD      A,1
                LD      BC,CF_SECTOR_COUNT
                OUT     (C),A
                LD      A,(CF_LBA)
                LD      BC,CF_LBA_LOW
                OUT     (C),A
                LD      A,(CF_LBA+1)
                LD      BC,CF_LBA_MID
                OUT     (C),A
                LD      A,(CF_LBA+2)
                LD      BC,CF_LBA_HIGH
                OUT     (C),A
                OR      A               ; Clear carry
                RET

; Poll until BSY clears. DE is a bounded timeout counter.
CF_WAIT_NOT_BUSY:
                LD      DE,$FFFF
                LD      BC,CF_STATUS
CF_WAIT_NOT_BUSY_LOOP:
                IN      A,(C)
                BIT     7,A
                JR      Z,CF_WAIT_NOT_BUSY_OK
                DEC     DE
                LD      A,D
                OR      E
                JR      NZ,CF_WAIT_NOT_BUSY_LOOP
                LD      A,CF_ERR_TIMEOUT
                SCF
                RET
CF_WAIT_NOT_BUSY_OK:
                IN      A,(C)
                OR      A               ; Clear carry, keep status in A
                RET

; Poll until DRQ is asserted. Return carry set on timeout or ATA error.
CF_WAIT_DRQ:
                LD      DE,$FFFF
                LD      BC,CF_STATUS
CF_WAIT_DRQ_LOOP:
                IN      A,(C)
                BIT     7,A
                JR      NZ,CF_WAIT_DRQ_AGAIN
                BIT     0,A
                JR      NZ,CF_WAIT_DRQ_ERROR
                BIT     5,A
                JR      NZ,CF_WAIT_DRQ_ERROR
                BIT     3,A
                JR      NZ,CF_WAIT_DRQ_OK
CF_WAIT_DRQ_AGAIN:
                DEC     DE
                LD      A,D
                OR      E
                JR      NZ,CF_WAIT_DRQ_LOOP
                LD      A,CF_ERR_TIMEOUT
                SCF
                RET
CF_WAIT_DRQ_ERROR:
                SCF
                RET
CF_WAIT_DRQ_OK:
                OR      A               ; Clear carry, keep status in A
                RET

; Check ATA ERR and device-fault bits in the status byte in A.
CF_CHECK_STATUS:
                BIT     0,A
                JR      NZ,CF_CHECK_STATUS_ERROR
                BIT     5,A
                JR      NZ,CF_CHECK_STATUS_ERROR
                OR      A
                RET
CF_CHECK_STATUS_ERROR:
                SCF
                RET
