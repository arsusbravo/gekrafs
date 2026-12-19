<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;
use RuntimeException;

/**
 * Base class for every seeder: seeders never run in production, where the database
 * holds the live data. db:seed is also blocked there (AppServiceProvider); this guard
 * covers seeders started any other way (tinker, code, $this->call()).
 */
abstract class ProductionSafeSeeder extends Seeder
{
    public function __invoke(array $parameters = [])
    {
        if (app()->isProduction()) {
            throw new RuntimeException(static::class.' refuses to run in production.');
        }

        return parent::__invoke($parameters);
    }
}
