<?php

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;

Route::get('/', function () {
    return view('home');
});

Route::get('/orders', function () {
    return DB::table('orders')->where('status', 'open')->get();
});
