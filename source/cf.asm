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
                LD      E,16            ; Read + verify attempts
CF_READ_RETRY:
                PUSH    DE
                CALL    CF_PREPARE_SECTOR
                JR      C,CF_XFER_ERR_POP
                LD      A,CF_CMD_READ
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_DRQ
                JR      C,CF_XFER_ERR_POP

                LD      HL,(CF_BUFFER)
                LD      BC,CF_DATA      ; B=0 (A15..A8=0), C=data port
                LD      E,2             ; Two 256-byte halves = 512 bytes
                LD      D,0
CF_READ_BLOCK:
                LD      C,CF_DATA
                IN      A,(C)
                LD      (HL),A
                INC     HL
                LD      C,CF_STATUS     ; Dummy status read toggles A2..A0 and
                IN      A,(C)           ; discharges $FF on bus before next $00
                DEC     D
                JR      NZ,CF_READ_BLOCK
                DEC     E
                JR      NZ,CF_READ_BLOCK

                CALL    CF_WAIT_NOT_BUSY
                JR      C,CF_XFER_ERR_POP
                CALL    CF_CHECK_STATUS
                JR      C,CF_XFER_ERR_POP

                CALL    CF_VERIFY_SECTOR
                JR      C,CF_XFER_ERR_POP
                JR      Z,CF_XFER_OK

                POP     DE
                DEC     E
                JR      NZ,CF_READ_RETRY
                LD      A,CF_ERR_TIMEOUT
                SCF
                RET

CF_XFER_OK:
                POP     DE
                OR      A               ; Clear carry on verified transfer
                RET

CF_XFER_ERR_POP:
                POP     DE
                SCF
                RET

CF_WRITE_SECTOR::
                LD      E,16            ; Write + read-back verify attempts
CF_WRITE_RETRY:
                PUSH    DE
                CALL    CF_PREPARE_SECTOR
                JR      C,CF_XFER_ERR_POP
                LD      A,CF_CMD_WRITE
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_DRQ
                JR      C,CF_XFER_ERR_POP

                LD      HL,(CF_BUFFER)
                LD      BC,CF_DATA      ; B=0 (A15..A8=0), C=data port
                LD      E,2             ; Two 256-byte halves = 512 bytes
                LD      D,0
CF_WRITE_BLOCK:
                LD      C,CF_DATA
                LD      A,(HL)
                OUT     (C),A
                INC     HL
                LD      C,CF_STATUS     ; Dummy status read toggles A2..A0 and
                IN      A,(C)           ; discharges $FF on bus before next $00
                DEC     D
                JR      NZ,CF_WRITE_BLOCK
                DEC     E
                JR      NZ,CF_WRITE_BLOCK

                CALL    CF_WAIT_NOT_BUSY
                JR      C,CF_XFER_ERR_POP
                CALL    CF_CHECK_STATUS
                JR      C,CF_XFER_ERR_POP

                CALL    CF_VERIFY_SECTOR
                JR      C,CF_XFER_ERR_POP
                JR      Z,CF_XFER_OK

                POP     DE
                DEC     E
                JR      NZ,CF_WRITE_RETRY
                LD      A,CF_ERR_TIMEOUT
                SCF
                RET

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

; Read back CF_LBA and compare all 512 bytes on the fly against (CF_BUFFER)
; without modifying RAM. Always drains all 512 bytes so DRQ clears cleanly.
; Return: Carry=1 on ATA/timeout error; Carry=0, Z=1 if all 512 bytes match;
;         Carry=0, NZ if any byte differed.
CF_VERIFY_SECTOR:
                CALL    CF_PREPARE_SECTOR
                RET     C
                LD      A,CF_CMD_READ
                LD      BC,CF_COMMAND
                OUT     (C),A
                CALL    CF_WAIT_DRQ
                RET     C

                LD      HL,(CF_BUFFER)
                LD      B,0             ; Keep B=0 (A15..A8=0) for all (C) I/O
                LD      E,0             ; Mismatch accumulator (0 = exact match)
                LD      D,0             ; First 256 bytes
CF_VERIFY_BLK1:
                LD      C,CF_DATA
                IN      A,(C)
                XOR     (HL)
                OR      E
                LD      E,A
                INC     HL
                LD      C,CF_STATUS
                IN      A,(C)
                DEC     D
                JR      NZ,CF_VERIFY_BLK1
                LD      D,0             ; Second 256 bytes
CF_VERIFY_BLK2:
                LD      C,CF_DATA
                IN      A,(C)
                XOR     (HL)
                OR      E
                LD      E,A
                INC     HL
                LD      C,CF_STATUS
                IN      A,(C)
                DEC     D
                JR      NZ,CF_VERIFY_BLK2

                PUSH    DE
                CALL    CF_WAIT_NOT_BUSY
                JR      C,CF_VERIFY_ERR
                CALL    CF_CHECK_STATUS
                JR      C,CF_VERIFY_ERR
                POP     DE
                LD      A,E
                OR      A               ; Carry=0; Z=1 iff all 512 bytes matched
                RET
CF_VERIFY_ERR:
                POP     DE
                SCF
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
