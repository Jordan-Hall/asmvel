<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('authors', function (Blueprint $table): void {
            $table->id();
            $table->string('username');
            $table->timestamps();
        });

        Schema::create('chirps', function (Blueprint $table): void {
            $table->id();
            $table->string('text');
            $table->foreignId('author_id')->constrained();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('chirps');
        Schema::dropIfExists('authors');
    }
};
