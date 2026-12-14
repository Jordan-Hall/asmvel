; ============================================================================
;  packages/pal/targets/avr/runtime.s
;  8-bit AVR (Arduino Uno / ATmega328P) Pure-Assembly HTTP/1.1 Runtime
;  Flash: < 600 bytes | Static SRAM: 32 bytes (fits in 2 KiB Arduino Uno!)
;  Routes over UART/SLIP/WiFi-AT bridge: GET /up, GET /api/health
; ============================================================================
.equ SPL, 0x3D
.equ SPH, 0x3E
.equ RAMEND_LO, 0xFF
.equ RAMEND_HI, 0x08             ; ATmega328P 2 KiB SRAM top = 0x08FF

.section .bss
req_line: .skip 32                ; 32-byte static request-line buffer (only 1.5% of 2 KiB SRAM!)

.section .progmem.data,"a",@progbits
resp_up:
    .asciz "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (avr-8bit)\r\nContent-Length: 2\r\n\r\nOK"
resp_health:
    .asciz "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5 (avr-8bit)\r\nContent-Type: application/json\r\n\r\n{\"status\":\"ok\",\"target\":\"avr-atmega328p\",\"bits\":8}\n"
resp_404:
    .asciz "HTTP/1.1 404 Not Found\r\nContent-Length: 21\r\n\r\n{\"error\":\"not found\"}"

.text
.globl main
main:
    ; Set 16-bit stack pointer to RAMEND (0x08FF)
    ldi  r16, RAMEND_LO
    out  SPL, r16
    ldi  r16, RAMEND_HI
    out  SPH, r16
    rcall av_pal_init

.Lserve_loop:
    ; Read HTTP request line (up to 31 bytes or '\n') into 32B req_line
    ldi  r26, lo8(req_line)       ; X = req_line
    ldi  r27, hi8(req_line)
    ldi  r18, 31
.Lrd_ch:
    rcall av_pal_getc
    st   X+, r24
    cpi  r24, 10                  ; '\n'
    breq .Lroute
    dec  r18
    brne .Lrd_ch

.Lroute:
    ; Dispatch on req_line[5] (first char after "GET /")
    lds  r20, req_line + 5
    cpi  r20, 'u'                 ; GET /up
    breq .Lsend_up
    cpi  r20, 'a'                 ; GET /api/health
    breq .Lsend_health

    ldi  r30, lo8(resp_404)
    ldi  r31, hi8(resp_404)
    rcall av_pal_write_progmem
    rjmp .Lserve_loop

.Lsend_up:
    ldi  r30, lo8(resp_up)
    ldi  r31, hi8(resp_up)
    rcall av_pal_write_progmem
    rjmp .Lserve_loop

.Lsend_health:
    ldi  r30, lo8(resp_health)
    ldi  r31, hi8(resp_health)
    rcall av_pal_write_progmem
    rjmp .Lserve_loop
