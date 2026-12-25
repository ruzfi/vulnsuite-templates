<!DOCTYPE html>
<html lang="{{ str_replace('_', '-', app()->getLocale()) }}">
    <head>
        <meta charset="utf-8">
        <title>{{ config('app.name') }}</title>
    </head>
    <body>
        <h1>{{ config('app.name') }}</h1>
        <p>Internal order tracking.</p>
        <p><a href="{{ url('/orders') }}">Open orders</a></p>
    </body>
</html>
