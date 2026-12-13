<?php

return [
    // Temporary CPU sampling only. Keep disabled for performance comparisons.
    'cpu_profile' => (bool) env('BENCHMARK_CPU_PROFILE', false),
];
