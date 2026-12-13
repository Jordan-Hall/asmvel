# Keep threads and Active Record connection capacity in sync.
thread_count = Integer(ENV.fetch("RAILS_MAX_THREADS", 3))
threads thread_count, thread_count

# Single-process mode by default; scale workers to allocated CPU, not host CPU.
workers Integer(ENV.fetch("WEB_CONCURRENCY", 0))
bind "tcp://[::]:#{ENV.fetch("PORT", 3000)}"

force_shutdown_after 20
worker_shutdown_timeout 25

plugin :tmp_restart
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
