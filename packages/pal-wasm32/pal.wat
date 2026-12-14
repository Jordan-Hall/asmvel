;; ============================================================================
;;  packages/pal/targets/wasm32/pal.wat
;;  Pure WebAssembly (WASI Preview 1 / Edge / Browser) Platform Abstraction Layer
;;  Zero C, zero Rust, zero libc — hand-written WebAssembly Text (WAT) assembly.
;; ============================================================================
(module
  ;; WASI Preview 1 host imports
  (import "wasi_snapshot_preview1" "fd_write"
    (func $wasi_fd_write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "clock_time_get"
    (func $wasi_clock_time_get (param i32 i64 i32) (result i32)))
  (import "wasi_snapshot_preview1" "random_get"
    (func $wasi_random_get (param i32 i32) (result i32)))

  (memory (export "memory") 1 4)

  ;; Scratch iovec area at 0x0100 (ptr:i32, len:i32) and nwritten at 0x0108
  ;; av_pal_write(fd, buf_ptr, len) -> bytes_written
  (func (export "av_pal_write") (param $fd i32) (param $buf i32) (param $len i32) (result i32)
    (i32.store (i32.const 0x0100) (local.get $buf))
    (i32.store (i32.const 0x0104) (local.get $len))
    (drop (call $wasi_fd_write
      (local.get $fd)
      (i32.const 0x0100)
      (i32.const 1)
      (i32.const 0x0108)))
    (i32.load (i32.const 0x0108))
  )

  ;; av_pal_clock_ns() -> i64 monotonic nanoseconds (WASI clock_id=1 MONOTONIC)
  (func (export "av_pal_clock_ns") (result i64)
    (drop (call $wasi_clock_time_get
      (i32.const 1)
      (i64.const 1)
      (i32.const 0x0110)))
    (i64.load (i32.const 0x0110))
  )

  ;; av_pal_random(buf_ptr, len) -> 0 ok
  (func (export "av_pal_random") (param $buf i32) (param $len i32) (result i32)
    (call $wasi_random_get (local.get $buf) (local.get $len))
  )
)
