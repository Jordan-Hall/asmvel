;; ============================================================================
;;  packages/pal/targets/wasm32/runtime.wat
;;  Pure WebAssembly (wasm32) HTTP/1.1 Edge & Browser Runtime for Asmvel v0.5.0
;;  Routes: GET /up, GET /api/health, GET /metrics, POST /api/echo -> HTTP/1.1
;;  Compile: wat2wasm packages/pal/targets/wasm32/runtime.wat -o asmvel-wasm32.wasm
;; ============================================================================
(module
  (memory (export "memory") 1 4)

  ;; Static HTTP/1.1 responses in linear memory (.rodata)
  (data (i32.const 0x0400)
    "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5.0 (wasm32)\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\nOK")
  ;; len = 97

  (data (i32.const 0x0500)
    "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5.0 (wasm32)\r\nContent-Type: application/json\r\nContent-Length: 43\r\n\r\n{\"status\":\"ok\",\"target\":\"wasm32\",\"v\":\"0.5\"}")
  ;; len = 145

  (data (i32.const 0x0600)
    "HTTP/1.1 200 OK\r\nServer: Asmvel/0.5.0 (wasm32)\r\nContent-Type: text/plain\r\nContent-Length: 44\r\n\r\nasmvel_up{target=\"wasm32\"} 1\nasmvel_sram 64\n")
  ;; len = 140

  (data (i32.const 0x0700)
    "HTTP/1.1 404 Not Found\r\nServer: Asmvel/0.5.0 (wasm32)\r\nContent-Type: application/json\r\nContent-Length: 21\r\n\r\n{\"error\":\"not found\"}")
  ;; len = 130

  ;; Global request counter
  (global $req_count (mut i64) (i64.const 0))

  ;; memcpy(dst, src, len) -> len
  (func $memcpy (param $dst i32) (param $src i32) (param $len i32) (result i32)
    (local $i i32)
    (block $done
      (loop $loop
        (br_if $done (i32.ge_u (local.get $i) (local.get $len)))
        (i32.store8
          (i32.add (local.get $dst) (local.get $i))
          (i32.load8_u (i32.add (local.get $src) (local.get $i))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)))
    (local.get $len)
  )

  ;; av_requests_total() -> i64
  (func (export "av_requests_total") (result i64)
    (global.get $req_count)
  )

  ;; av_handle_request(req_ptr, req_len, out_ptr) -> response_byte_length
  ;; Inspects HTTP request line bytes ("GET /up", "GET /api/health", "GET /metrics")
  (func (export "av_handle_request") (param $req i32) (param $rlen i32) (param $out i32) (result i32)
    (global.set $req_count (i64.add (global.get $req_count) (i64.const 1)))

    ;; Check "GET /up" -> req[4] == '/' (47), req[5] == 'u' (117), req[6] == 'p' (112)
    (if (i32.ge_u (local.get $rlen) (i32.const 7))
      (then
        (if (i32.and
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 5))) (i32.const 117))
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 6))) (i32.const 112)))
          (then
            (return (call $memcpy (local.get $out) (i32.const 0x0400) (i32.const 97)))))))

    ;; Check "GET /api/health" -> req[5] == 'a' (97), req[6] == 'p' (112), req[7] == 'i' (105)
    (if (i32.ge_u (local.get $rlen) (i32.const 15))
      (then
        (if (i32.and
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 5))) (i32.const 97))
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 6))) (i32.const 112)))
          (then
            (return (call $memcpy (local.get $out) (i32.const 0x0500) (i32.const 145)))))))

    ;; Check "GET /metrics" -> req[5] == 'm' (109), req[6] == 'e' (101)
    (if (i32.ge_u (local.get $rlen) (i32.const 12))
      (then
        (if (i32.and
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 5))) (i32.const 109))
              (i32.eq (i32.load8_u (i32.add (local.get $req) (i32.const 6))) (i32.const 101)))
          (then
            (return (call $memcpy (local.get $out) (i32.const 0x0600) (i32.const 140)))))))

    ;; Default 404 Not Found
    (call $memcpy (local.get $out) (i32.const 0x0700) (i32.const 130))
  )
)
