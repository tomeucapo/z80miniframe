
;; casette.asm
;;
;; Library implements Dragon Data casette format using same block formats.
;; get from Inside the Dragon Book (p. 214-215)
;;
;; Tomeu Capó 2022
;;

include "casette.inc"
include "globals.inc"

            extern  PPI_SND_BYTE, PPI_RCV_BYTE, PPI_RBIT, PPI_RCAL, PPI_CANCEL
            extern  CASMON, CASMOF
            extern  PAUSE, CON_PRINT
            extern  CON_NL, CON_PUTC

;;
;; CASWRFILE - Send file to tape
;;
;;  HL = Address of filename characters (not NUL terminated)
;;  A  = Filename length
;;  DE = Address of file data
;;  BC = Total number of data bytes
;;  Saves a Dragon BASIC file. Destroys: A, BC, DE, HL
;;

CASWRFILE::
            LD  (CFLEN), A
            LD  A, B
            OR  C                    ; Nothing to save?
            RET Z

            LD  (CASREM), BC
            LD  (CDPTR), DE
            LD  (CFNPTR), HL

            ; Dragon namefile field has a fixed eight-character name.
            LD  A, (CFLEN)
            CP  8
            JR  C, NAME_LEN_OK
            LD  A, 8
            LD  (CFLEN), A
NAME_LEN_OK:
            LD  HL, CNMBUF
            LD  B, 8
            LD  A, ' '
PAD_NAME:
            LD  (HL), A
            INC HL
            DJNZ PAD_NAME

            LD  HL, (CFNPTR)
            LD  DE, CNMBUF
            LD  A, (CFLEN)
            OR  A
            JR  Z, NAME_PADDED
            LD  B, A
COPY_NAME:
            LD  A, (HL)
            LD  (DE), A
            INC HL
            INC DE
            DJNZ COPY_NAME
NAME_PADDED:
            ; BASIC program: tokenised/binary, continuous, no EXEC/load address.
            LD  HL, CNMBUF+8
            LD  B, 7
            XOR A
CLEAR_NAME_METADATA:
            LD  (HL), A
            INC HL
            DJNZ CLEAR_NAME_METADATA

            CALL PR_STATUS

            CALL CASMON             ; Start cassette motor via PC1
            LD   BC, 5000           ; Allow the motor to get up to speed
            CALL PAUSE
            ; Initial leader: 8 x LeadLen (~2.7 s of tape at 4 MHz).
            ; A single 128-byte leader lasts only ~0.35 s on tape -
            ; the deck is still accelerating and the reader's
            ; calibration eats into it (at the Dragon's ~1 MHz the
            ; same 128 bytes occupied ~4x more tape time). Per-block
            ; leaders below stay at LeadLen: the reader is already
            ; calibrated by then and only re-acquires sync.
            LD  B, LeadLen
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER
            CALL CASWRLEADER

            LD  DE, CNMBUF
            LD  B, NameFileLen
            LD  C, BlkNameFileType
            CALL CASWRBLOCK

            LD BC, 5000             ; Blank section of tape (wait 0.5 seconds)
            CALL PAUSE

            LD  B, LeadLen          ; Leader before data
            CALL CASWRLEADER

            ; Write data in blocks of at most 255 bytes. A zero length byte
            ; means an empty block, not 256 bytes.
SNDBLK:
            LD  HL, (CASREM)
            LD  A, H
            OR  L
            JR  Z, SEND_EOF

            LD  A, H
            OR  A
            JR  NZ, FULL_BLOCK
            LD  A, L
            LD  B, A
            LD  (CCHUNK), A
            JR  WRITE_BLOCK
FULL_BLOCK:
            LD  B, MaxDataLen
            LD  A, MaxDataLen
            LD  (CCHUNK), A
WRITE_BLOCK:
            ; Leader before every block: the reader re-acquires sync
            ; (CRRSYNC=0) at each block, so a single $55 preamble byte
            ; leaves too little margin - notably for the EOF block.
            LD  B, LeadLen
            CALL CASWRLEADER
            LD  A, (CCHUNK)
            LD  B, A
            LD  C, BlkDataType
            LD  DE, (CDPTR)
            CALL CASWRBLOCK
            LD  (CDPTR), DE

            LD  HL, (CASREM)
            LD  A, (CCHUNK)
            LD  E, A
            LD  D, 0
            OR  A                    ; Clear carry before subtraction
            SBC HL, DE
            LD  (CASREM), HL
            JR  SNDBLK

SEND_EOF:
            LD  B, LeadLen          ; Leader before EOF block (see WRITE_BLOCK)
            CALL CASWRLEADER
            LD  B, 0
            LD  C, BlkEOFType
            LD  DE, (CDPTR)
            CALL CASWRBLOCK

            CALL CASMOF             ; Stop cassette motor
            CALL CON_NL
            RET

PR_STATUS:
            LD  HL, CASWRMSG        ; Print message and filename to save
            CALL CON_PRINT
            LD  HL, CNMBUF
            LD  A, (CFLEN)
            OR  A
            JR  Z, PR_STATUS_DONE
            LD  B, A
PR_STATUS_NAME:
            LD  A, (HL)
            PUSH HL
            PUSH BC
            CALL CON_PUTC
            POP  BC
            POP  HL
            INC  HL
            DJNZ PR_STATUS_NAME
PR_STATUS_DONE:
            LD A,' '
            CALL CON_PUTC
            RET

;;
;; CASWRBLOCK - Send block data to tape
;;
;;  B = Data length (00-FF; zero means no data)
;;  C = Block type (00 = Namefile block, 01 = Data block, FF = End of file)
;;  DE = Data address
;;  Destoys: A, BC, HL
;;

CASWRBLOCK:
            DI
            XOR  A                   ; Clear checksum
            LD   (CASCHKSUM), A

            PUSH BC
            LD   A, LeadByte         ; Send 1 byte leader
            CALL PPI_SND_BYTE
            LD   A, SyncByte         ; Send sync byte 
            CALL PPI_SND_BYTE
            POP BC

            LD  A, (CASCHKSUM)
            ADD C
            LD (CASCHKSUM), A
        
            LD   A, C                ; Send block type
            PUSH BC
            CALL PPI_SND_BYTE        ; Send length to tape
            POP BC

            LD  A, (CASCHKSUM)
            ADD B
            LD (CASCHKSUM), A

            LD   A, B                ; Get lenght and send to tape
            PUSH BC
            CALL PPI_SND_BYTE        ; Send length to tape
            POP BC

            LD   A, B
            OR   A
            JR   Z, DATA_DONE        ; Zero length is a genuinely empty block

SNDDATA:    LD  A, (DE)               ; Get data from buffer
            
            LD  C, A                  ; Update checksum
            LD  A, (CASCHKSUM)
            ADD C
            LD (CASCHKSUM), A
            LD A, C

            PUSH BC                    ; Send byte to tape   
            CALL PPI_SND_BYTE
            POP BC

            INC DE
            DEC B
            JR NZ, SNDDATA

DATA_DONE:
            LD   A, (CASCHKSUM)        ; Send checksum byte
            CALL PPI_SND_BYTE

            LD   A, LeadByte           ; Send 1 byte leader
            CALL PPI_SND_BYTE
            EI

            RET


;;
;; CASWRLEADER - Send leader to tape
;;  B = Number bytes of leader
;;

CASWRLEADER::
            DI
            PUSH HL
SNDLEAD:    LD A, LeadByte          
            PUSH BC
            CALL PPI_SND_BYTE
            POP BC
            DJNZ SNDLEAD

            POP HL
            EI
            
            RET

;;
;; CASRDFILE - Read a Dragon BASIC cassette file.
;;  HL = requested filename characters (or 0 to accept any name)
;;  A  = requested filename length (0 accepts any name)
;;  DE = destination address
;;  BC = destination capacity
;;  Returns DE = first byte after loaded file, carry set on error.
;;

CASRDFILE::
            LD  (CFNPTR), HL
            LD  (CFLEN), A
            LD  (CDPTR), DE
            LD  (CASREM), BC
            LD  HL, 0
            LD  (CLDSIZ), HL
            XOR A
            LD  (CBTYPE), A         ; stage-2 dump: 00 until a header arrives
            LD  (CBLEN), A
            LD  (CASPAD), A         ; block-receive subcode E= (see CASRDBLOCK)

            LD  HL, CASRDSEARCHMSG
            CALL CON_PRINT
            CALL CON_NL
            DI
            CALL CASMON             ; Start cassette motor via PC1
            LD  A, (CFLEN)
            CP  8
            JR  C, RFILE_NAME_LEN_OK
            LD  A, 8
            LD  (CFLEN), A
RFILE_NAME_LEN_OK:
            CALL PPI_RCAL
            JP  C, RERR1

            ; Each file starts with a 15-byte BASIC namefile block.
            ; Show its name as soon as it is read; if a name was
            ; requested and this is not it, skip this file (below)
            ; and search the next one.
RFILE_NAMEBLOCK:
            LD  HL, NameFileLen
            LD  (CBMAX), HL
            LD  DE, CNMBUF
            CALL CASRDBLOCK
            JP  C, RERR2
            CP  BlkNameFileType
            JP  NZ, RERR3
            LD  A, B
            CP  NameFileLen
            JP  NZ, RERR4
            CALL PR_RFILE_FOUND     ; "Found: <name>" (also prints
                                    ; names that turn out unsupported)
            LD  A, (CNMBUF+8)       ; Only tokenised BASIC files supported
            OR  A
            JP  NZ, RERR5
            LD  A, (CNMBUF+9)       ; Reject ASCII text BASIC files
            OR  A
            JP  NZ, RERR5
            LD  A, (CNMBUF+10)      ; BASIC data is continuous
            OR  A
            JP  NZ, RERR5

            ; If a name was supplied, compare it with the padded 8-byte field.
            LD  A, (CFLEN)
            OR  A
            JR  Z, RFILE_FOUND
            LD  (CLEFT), A
            LD  HL, CNMBUF
            LD  DE, (CFNPTR)
            LD  B, 8
RFILE_NAME_LOOP:
            LD  A, (CLEFT)
            OR  A
            JR  Z, RFILE_NAME_SPACE
            LD  A, (DE)
            INC DE
            LD  C, A
            LD  A, (CLEFT)
            DEC A
            LD  (CLEFT), A
            LD  A, C
            JR  RFILE_NAME_COMPARE
RFILE_NAME_SPACE:
            LD  A, ' '
RFILE_NAME_COMPARE:
            CP  (HL)
            JR  NZ, RFILE_SKIPFILE  ; not the requested file: skip it
            INC HL
            DJNZ RFILE_NAME_LOOP

RFILE_FOUND:
            ; Requested name (or any name): fall through and load it.
RFILE_DATA:
            ; Each data block is checked before advancing to the next one.
            LD  HL, (CASREM)
            LD  (CBMAX), HL
            LD  DE, (CDPTR)
            CALL CASRDBLOCK
            JP  C, RERR7
            CP  BlkEOFType
            JR  Z, RFILE_EOF
            CP  BlkDataType
            JP  NZ, RERR8

            LD  (CDPTR), DE
            LD  A, B
            LD  E, A
            LD  D, 0
            LD  HL, (CASREM)
            OR  A
            SBC HL, DE
            LD  (CASREM), HL
            LD  HL, (CLDSIZ)
            ADD HL, DE
            LD  (CLDSIZ), HL
            JR  RFILE_DATA

; Discard one whole file (blocks until its EOF block) and search
; the next namefile block. Blocks are thrown at the destination
; start as scratch (overwritten on every iteration): CDPTR and
; CASREM stay untouched because nothing is loaded yet. RUN/STOP
; or ESC cancels between blocks, like the calibration wait.
RFILE_SKIPFILE:
            LD  HL, (CASREM)
            LD  (CBMAX), HL
            LD  DE, (CDPTR)
            CALL CASRDBLOCK
            JP  C, RERR7            ; receive failure while skipping
            CP  BlkEOFType
            JP  Z, RFILE_NAMEBLOCK  ; EOF: next file (or tape end)
            CP  BlkDataType
            JP  NZ, RERR8
            CALL PPI_CANCEL
            JR  C, RFILE_SKIP_CANCEL
            JR  RFILE_SKIPFILE
RFILE_SKIP_CANCEL:
            LD  A, 12               ; 'C': cancelled by RUN/STOP/ESC
            LD  (CCHUNK), A
            JP  RFILE_ERROR

RFILE_EOF:
            LD  HL, (CLDSIZ)
            LD  A, H
            OR  A
            JR  NZ, RFILE_CHECK_END
            LD  A, L
            CP  2
            JP  C, RERR9
RFILE_CHECK_END:
            LD  HL, (CDPTR)
            DEC HL
            LD  A, (HL)
            OR  A
            JP  NZ, RERR10
            DEC HL
            LD  A, (HL)
            OR  A
            JP  NZ, RERR10
            LD  DE, (CDPTR)
            CALL CASMOF
            EI
            OR  A                       ; Successful return, carry clear
            RET

; Error stage codes (stored in CCHUNK, unused by the reader):
; C=search cancelled with RUN/STOP (PPI_RCAL now waits indefinitely
; for signal, so 1/B no longer occur; a name mismatch no longer
; aborts either - the file is skipped and the search continues)
; 2=namefile block 3=namefile type 4=namefile len 5=metadata
; 7=data/EOF block 8=data type 9=EOF size 10=A=end check
RERR1:      LD  A, (CCHUNK)     ; PPI_RCAL sets 12 ('C') on cancel
            CP  12
            JP  Z, RFILE_ERROR
            LD  A, 1
            JR  RERR_SET
RERR2:      LD  A, 2
            JR  RERR_SET
RERR3:      LD  A, 3
            JR  RERR_SET
RERR4:      LD  A, 4
            JR  RERR_SET
RERR5:      LD  A, 5
            JR  RERR_SET
RERR7:      LD  A, 7
            JR  RERR_SET
RERR8:      LD  A, 8
            JR  RERR_SET
RERR9:      LD  A, 9
            JR  RERR_SET
RERR10:     LD  A, 10
RERR_SET:
            LD  (CCHUNK), A
            JP  RFILE_ERROR

RFILE_ERROR:
            CALL CASMOF
            EI
            CALL PR_RFILE_ERROR
            SCF
            RET

; Print "CASERR <stage> <bytes loaded, hex>" before the ?IO Error.
PR_RFILE_ERROR:
            LD  HL, CASERRMSG
            CALL CON_PRINT
            LD  A, (CCHUNK)
            CP  10
            JR  C, CASERR_DIGIT
            ADD A, 55             ; 10 -> 'A'
            JR  CASERR_OUT
CASERR_DIGIT:
            ADD A, 48             ; '0'
CASERR_OUT:
            PUSH HL
            CALL CON_PUTC
            POP  HL
            LD  A, ' '
            PUSH HL
            CALL CON_PUTC
            POP  HL
            LD  HL, (CLDSIZ)
            LD  B, 4
CASERR_HEX:
            PUSH BC
            PUSH HL
            ADD HL, HL
            ADD HL, HL
            ADD HL, HL
            ADD HL, HL
            LD  A, H
            AND $0F
            CP  10
            JR  C, CASERR_HEX_DIGIT
            ADD A, 55
            JR  CASERR_HEX_PUT
CASERR_HEX_DIGIT:
            ADD A, 48
CASERR_HEX_PUT:
            CALL CON_PUTC
            POP  HL
            POP  BC
            DJNZ CASERR_HEX
            ; Stages 1/B (calibration) and 2 (namefile block): also
            ; dump the calibration range and, for stage 2, whatever
            ; block header was received (TYP/LEN stay 00 if the sync
            ; byte was never found).
            ; MIN=FF MAX=00 SYNC=0: never locked (PA4 static/no edges).
            ; MIN=FF MAX=00 SYNC=1: locked but every period overflowed.
            LD  A, (CCHUNK)
            CP  1
            JR  Z, CASERR_STAGE1
            CP  2
            JR  Z, CASERR_STAGE1
            CP  11
            JR  NZ, CASERR_RET
CASERR_STAGE1:
            CALL CON_NL         ; second line, fits 40-column screens
            LD  HL, CASERRMINMSG
            CALL CON_PRINT
            LD  A, (CRRMIN)
            CALL PR_HEX8
            LD  HL, CASERRMAXMSG
            CALL CON_PRINT
            LD  A, (CRRMAX)
            CALL PR_HEX8
            LD  HL, CASERRTHRMSG
            CALL CON_PRINT
            LD  A, (CRRTHR)
            CALL PR_HEX8
            CALL CON_NL         ; third line
            LD  HL, CASERRVALMSG
            CALL CON_PRINT
            LD  A, (CRRVAL)
            CALL PR_HEX8
            LD  HL, CASERRTYPMSG
            CALL CON_PRINT
            LD  A, (CBTYPE)
            CALL PR_HEX8
            LD  HL, CASERRLENMSG
            CALL CON_PRINT
            LD  A, (CBLEN)
            CALL PR_HEX8
            LD  HL, CASERREMSG
            CALL CON_PRINT
            LD  A, (CASPAD)
            CALL PR_HEX8
            LD  HL, CASERRSYNCMSG
            CALL CON_PRINT
            LD  A, (CRRSYNC)
            ADD A, 48
            JP  CON_PUTC        ; tail-call: returns to RFILE_ERROR
CASERR_RET:
            RET

; Print A as two hex digits. Clobbers A, preserves HL/BC.
PR_HEX8:
            PUSH AF
            RRCA
            RRCA
            RRCA
            RRCA
            CALL PR_HEX4
            POP  AF
            CALL PR_HEX4
            RET

; Print low nibble of A as one hex digit.
PR_HEX4:
            AND $0F
            CP  10
            JR  C, PR_HEX4_DIGIT
            ADD A, 55
            JR  PR_HEX4_OUT
PR_HEX4_DIGIT:
            ADD A, 48
PR_HEX4_OUT:
            JP  CON_PUTC

PR_RFILE_FOUND:
            LD  HL, CASRDFOUNDMSG
            CALL CON_PRINT

            ; Print the 8-byte name without its right-padding spaces.
            LD  A, 8
            LD  (CLEFT), A
            LD  HL, CNMBUF+7
RFILE_TRIM_NAME:
            LD  A, (CLEFT)
            OR  A
            JR  Z, RFILE_NAME_TRIMMED
            LD  A, (HL)
            CP  ' '
            JR  NZ, RFILE_NAME_TRIMMED
            DEC HL
            LD  A, (CLEFT)
            DEC A
            LD  (CLEFT), A
            JR  RFILE_TRIM_NAME
RFILE_NAME_TRIMMED:
            LD  A, (CLEFT)
            OR  A
            JR  Z, RFILE_FOUND_NL
            LD  B, A
            LD  HL, CNMBUF
RFILE_PRINT_NAME:
            LD  A, (HL)
            PUSH HL
            PUSH BC
            CALL CON_PUTC
            POP  BC
            POP  HL
            INC HL
            DJNZ RFILE_PRINT_NAME
RFILE_FOUND_NL:
            CALL CON_NL
            DI                      ; CON_PUTC enables interrupts while printing
            RET

;;
;; CASRDBLOCK - Find sync, receive and checksum one block.
;;  DE = destination for payload
;;  CBMAX = maximum allowed payload length
;;  Returns A = block type, B = payload length, DE = next destination.
;;  Carry set on timeout, invalid length, checksum or trailer.
;;

CASRDBLOCK:
            XOR  A
            LD   (CASPAD), A        ; diagnostic subcode (see RDBLOCK_FAIL)
RDBLOCK_SEARCH:
            CALL CASRDFIND
            JR   C, RDBLOCK_FAIL1   ; 1 = sync search timeout
            CALL PPI_RCV_BYTE
            JR   C, RDBLOCK_FAIL2   ; 2 = type byte timeout
            LD   (CBTYPE), A
            LD   (CASCHKSUM), A

            CALL PPI_RCV_BYTE
            JR   C, RDBLOCK_FAIL3   ; 3 = length byte timeout
            LD   (CBLEN), A

            ; Reject false syncs (found inside the alternating leader
            ; when boundary cycles decode by chance): a real header
            ; has type 00/01/$FF. Keep scanning instead of aborting.
            LD   A, (CBTYPE)
            CP   BlkEOFType
            JR   Z, RDBLOCK_HDR_OK
            CP   BlkDataType
            JR   Z, RDBLOCK_HDR_OK
            CP   BlkNameFileType
            JR   NZ, RDBLOCK_SEARCH
RDBLOCK_HDR_OK:

            ; Check the payload fits its destination before writing any bytes.
            LD   A, (CBMAX+1)
            OR   A
            JR   NZ, RDBLOCK_SIZE_OK
            LD   B, A
            LD   A, (CBMAX)
            LD   B, A
            LD   A, (CBLEN)
            CP   B
            JR   C, RDBLOCK_SIZE_OK
            JR   Z, RDBLOCK_SIZE_OK
            JR   RDBLOCK_SEARCH     ; oversize: false sync, keep scanning
RDBLOCK_SIZE_OK:
            LD   A, (CASCHKSUM)
            LD   B, A
            LD   A, (CBLEN)
            ADD  B
            LD   (CASCHKSUM), A

            LD   A, (CBLEN)
            LD   B, A
            LD   A, B
            OR   A
            JR   Z, RDBLOCK_CHECKSUM
RDBLOCK_DATA:
            PUSH BC
            CALL PPI_RCV_BYTE
            POP  BC
            JR   C, RDBLOCK_FAIL5   ; 5 = data byte timeout
            LD   C, A
            LD   A, (CASCHKSUM)
            ADD  C
            LD   (CASCHKSUM), A
            LD   A, C
            LD   (DE), A
            INC  DE
            DEC  B
            JR   NZ, RDBLOCK_DATA

RDBLOCK_CHECKSUM:
            CALL PPI_RCV_BYTE
            JR   C, RDBLOCK_FAIL6   ; 6 = checksum byte timeout
            LD   B, A
            LD   A, (CASCHKSUM)
            CP   B
            JR   NZ, RDBLOCK_FAIL7  ; 7 = checksum mismatch (B=received)
            CALL PPI_RCV_BYTE
            JR   C, RDBLOCK_FAIL8   ; 8 = trailer byte timeout
            CP   LeadByte
            JR   NZ, RDBLOCK_FAIL9  ; 9 = trailer byte mismatch
            LD   A, (CBLEN)
            LD   B, A
            LD   A, (CBTYPE)
            OR   A                       ; Clear carry on success
            RET
; Diagnostic subcodes in CASPAD (printed as E= in the stage dump):
; 1 sync timeout, 2 type timeout, 3 length timeout,
; 5 data timeout, 6 checksum timeout, 7 checksum mismatch,
; 8 trailer timeout, 9 trailer mismatch.
; (Invalid type / oversize payload at RDBLOCK_SEARCH are now treated
; as false syncs and rescanned, not aborts; there is no subcode 4.)
RDBLOCK_FAIL1:
            LD   A, 1
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL2:
            LD   A, 2
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL3:
            LD   A, 3
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL5:
            LD   A, 5
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL6:
            LD   A, 6
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL7:
            LD   A, B               ; save received checksum for dump (VAL=)
            LD   (CRRVAL), A
            LD   A, 7
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL8:
            LD   A, 8
            JR   RDBLOCK_FAIL
RDBLOCK_FAIL9:
            LD   A, 9
RDBLOCK_FAIL:
            LD   (CASPAD), A
            SCF
            RET

;;
;; CASRDFIND - Scan the serial bit stream for the $3C sync byte.
;; Sync is detected bit-by-bit so byte phase can be arbitrary after the leader.
;;

CASRDFIND:
            XOR  A
            LD   (CRRWIN), A
            LD   (CRRBITS), A
            LD   (CRRSYNC), A            ; Re-acquire after inter-block gaps
RDFIND_BIT:
            CALL PPI_RBIT
            RET  C
            LD   (CRRVAL), A
            LD   A, (CRRWIN)
            SRL  A
            LD   (CRRWIN), A
            LD   A, (CRRVAL)
            OR   A
            JR   Z, RDFIND_COUNT
            LD   A, (CRRWIN)
            OR   $80
            LD   (CRRWIN), A
RDFIND_COUNT:
            LD   A, (CRRBITS)
            CP   8
            JR   NC, RDFIND_TEST
            INC  A
            LD   (CRRBITS), A
            JR   RDFIND_BIT
RDFIND_TEST:
            LD   A, (CRRWIN)
            CP   SyncByte
            JR   NZ, RDFIND_BIT
            OR   A                       ; Clear carry on success
            RET

CASWRMSG:       .BYTE "Saving file: ", 0
CASRDSEARCHMSG: .BYTE "Searching ... (Press RUN/STOP to cancel)", 0
CASRDFOUNDMSG:  .BYTE "Found: ", 0
CASERRMSG:      .BYTE "CASERR ", 0
CASERRMINMSG:   .BYTE " MIN=", 0
CASERRMAXMSG:   .BYTE " MAX=", 0
CASERRTHRMSG:   .BYTE " THR=", 0
CASERRVALMSG:   .BYTE " VAL=", 0
CASERRTYPMSG:   .BYTE " TYP=", 0
CASERRLENMSG:   .BYTE " LEN=", 0
CASERREMSG:     .BYTE " E=", 0
CASERRSYNCMSG:  .BYTE " SYNC=", 0
