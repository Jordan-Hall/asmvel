<?php

namespace App\Http\Controllers;

use App\Models\Chirp;
use Illuminate\Contracts\Pagination\LengthAwarePaginator;

class ChirpController extends Controller
{
    public function index(): LengthAwarePaginator
    {
        return Chirp::with('author')->orderByDesc('id')->paginate(50);
    }

    public function show(Chirp $chirp): Chirp
    {
        return $chirp->load('author');
    }
}
