<?php

namespace App\Providers;

use Illuminate\Support\ServiceProvider;
use Laravel\Octane\Events\RequestHandled;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        if (! config('diagnostics.cpu_profile') || ! extension_loaded('excimer')) {
            return;
        }

        // Per-worker, opt-in diagnostics. Stack names only, never request data.
        // Excimer's CPU clock measures this PHP thread, not time waiting for I/O.
        $profiler = new \ExcimerProfiler;
        $profiler->setEventType(EXCIMER_CPU);
        $profiler->setPeriod(0.005);
        $path = storage_path('logs/benchmark-cpu.collapsed');
        touch($path);
        chmod($path, 0600);

        // Keep the CPU clock running across requests, so short requests are not
        // systematically omitted by resetting the sampling period each time.
        $profiler->start();

        $this->app['events']->listen(RequestHandled::class, function () use ($profiler, $path) {
            $log = $profiler->flush();
            if ($log->getEventCount() > 0) {
                file_put_contents($path, $log->formatCollapsed(), FILE_APPEND | LOCK_EX);
            }
        });
    }
}
