<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    public function up(): void
    {
        DB::transaction(function (): void {
            $timestamp = '2026-01-01 00:00:00';

            for ($id = 1; $id <= 10; $id++) {
                DB::table('authors')->insert([
                    'id' => $id,
                    'username' => "author{$id}",
                    'created_at' => $timestamp,
                    'updated_at' => $timestamp,
                ]);
            }

            for ($id = 1; $id <= 200; $id++) {
                DB::table('chirps')->insert([
                    'id' => $id,
                    'text' => "Chirp {$id}",
                    'author_id' => (($id - 1) % 10) + 1,
                    'created_at' => $timestamp,
                    'updated_at' => $timestamp,
                ]);
            }
        });
    }

    public function down(): void
    {
        DB::transaction(function (): void {
            DB::table('chirps')->whereBetween('id', [1, 200])->delete();
            DB::table('authors')->whereBetween('id', [1, 10])->delete();
        });
    }
};
