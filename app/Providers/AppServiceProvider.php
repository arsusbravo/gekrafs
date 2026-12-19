<?php

namespace App\Providers;

use Illuminate\Database\Console\Seeds\SeedCommand;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\ServiceProvider;
use Illuminate\Validation\Rules\Password;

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
        // The production server's MySQL/MariaDB limits index keys to 767 bytes. With utf8mb4
        // (4 bytes per character) an indexed string column can hold at most 191 characters.
        Schema::defaultStringLength(191);

        // Protect the live data: in production refuse migrate:fresh, migrate:refresh,
        // migrate:reset, migrate:rollback, db:wipe and db:seed.
        DB::prohibitDestructiveCommands($this->app->environment('production'));
        SeedCommand::prohibit($this->app->environment('production'));

        // Used wherever a password is set or changed (admin users page, "My account").
        Password::defaults(fn () => $this->app->environment('production')
            ? Password::min(10)->letters()->numbers()
            : Password::min(8));
    }
}
