; ============================================================================
;  packages/pal/targets/avr/pal.s
;  8-bit AVR (Arduino Uno / Nano / ATmega328P) Pure Assembly PAL
;  CPU: 8-bit AVR RISC (16 MHz, 32 KiB Flash, 2 KiB SRAM)
;  Zero C, zero Arduino SDK, zero heap — direct ATmega328P MMIO registers!
; ============================================================================
.equ UCSR0A, 0xC0
.equ UCSR0B, 0xC1
.equ UCSR0C, 0xC2
.equ UBRR0L, 0xC4
.equ UBRR0H, 0xC5
.equ UDR0,   0xC6
.equ TCNT0,  0x26       ; I/O address for Timer/Counter0
.equ TCCR0B, 0x25       ; Timer0 prescaler control
.equ UDRE0,  5          ; Data Register Empty bit in UCSR0A
.equ RXC0,   7          ; Receive Complete bit in UCSR0A

.text

;;; Initialize ATmega328P UART0 (115200 8N1 @ 16 MHz, U2X0=1, UBRR=16) & Timer0
.globl av_pal_init
av_pal_init:
    ldi  r16, 0x02                ; U2X0 double-speed UART mode
    sts  UCSR0A, r16
    ldi  r16, 0
    sts  UBRR0H, r16
    ldi  r16, 16                  ; 115200 baud @ 16 MHz
    sts  UBRR0L, r16
    ldi  r16, 0x18                ; RXEN0 | TXEN0
    sts  UCSR0B, r16
    ldi  r16, 0x06                ; 8-bit data, 1 stop bit, no parity
    sts  UCSR0C, r16
    ldi  r16, 0x03                ; Timer0 prescaler /64 (4 us/tick)
    out  TCCR0B, r16
    ret

;;; av_pal_putc(r24 = byte) — blocking write 1 byte to UART0
.globl av_pal_putc
av_pal_putc:
1:  lds  r17, UCSR0A
    sbrs r17, UDRE0
    rjmp 1b
    sts  UDR0, r24
    ret

;;; av_pal_getc() -> r24 = received byte from UART0
.globl av_pal_getc
av_pal_getc:
1:  lds  r17, UCSR0A
    sbrs r17, RXC0
    rjmp 1b
    lds  r24, UDR0
    ret

;;; av_pal_write_progmem(r30:r31 (Z) = Flash NUL-terminated string)
;;; Streams HTTP responses directly from Flash (PROGMEM) with ZERO SRAM used!
.globl av_pal_write_progmem
av_pal_write_progmem:
1:  lpm  r24, Z+
    tst  r24
    breq 2f
    rcall av_pal_putc
    rjmp 1b
2:  ret

;;; av_pal_clock_ticks() -> r24 = Timer0 monotonic hardware counter (4 us ticks)
.globl av_pal_clock_ticks
av_pal_clock_ticks:
    in   r24, TCNT0
    ret

;;; av_pal_random_byte() -> r24 = jittered hardware entropy byte from Timer0
.globl av_pal_random_byte
av_pal_random_byte:
    in   r24, TCNT0
    swap r24
    in   r25, TCNT0
    eor  r24, r25
    ret
