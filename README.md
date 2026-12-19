# GEKRAFS DPLN Belanda

Website of GEKRAFS DPLN Belanda: a public site (Blade, English/Dutch/Indonesian) and an admin
area (Vue 3 SPA) for events, news and users. Laravel 13, PHP 8.4, Node 22, MySQL.

## Local development

### With Herd (unchanged)

The site runs at http://gekrafs.test with your normal `.env`.

```sh
composer install
npm ci
npm run dev        # or: npm run build
php artisan test
```

### With Docker (optional, next to Herd)

```sh
docker compose -f compose.dev.yaml up -d      # app, Vite (hot reload), MySQL 8.4
```

- Site: http://localhost:8095 (change with `DEV_APP_PORT`)
- Vite dev server: http://localhost:5173
- MySQL: `127.0.0.1:33095` (change with `DEV_DB_PORT`), database and user `gekrafs`, password `secret`

New migrations run automatically on start. Other commands:

```sh
docker compose -f compose.dev.yaml exec app php artisan migrate
docker compose -f compose.dev.yaml exec app php artisan db:seed   # demo content and accounts
docker compose -f compose.dev.yaml logs -f
docker compose -f compose.dev.yaml down          # stop (add -v to delete the dev database)
```

The containers use your `.env` but override the database and URL settings, and they never cache
config, so Herd keeps working at the same time. If Vite is killed instead of stopped and
`public/hot` stays behind, delete that file (otherwise Herd pages look for a dev server).

## Production (Docker)

The server runs Traefik (network `proxy`) and a shared MySQL 8.4 (network `db`, host `mysql`)
separately. This repository provides only the app container (`compose.yml`).

### First deploy

```sh
./add-site.sh gekrafs arsusbravo/gekrafs gekrafs.nl
```

The repository is cloned to `/srv/apps/gekrafs`. Create `.env` there from
`.env.production.example` and fill in `SITE`, `DOMAIN`, `APP_KEY`, `APP_URL` and the `DB_*` values.
Then start it:

```sh
cd /srv/apps/gekrafs
docker compose up -d --build
```

Every push to `main` deploys again (`.github/workflows/deploy.yml`).

On every start, the container runs only migrations that have not run yet (`migrate --force`), then
caches config, routes and views. It never runs seeders. In production these commands are blocked:
`migrate:fresh`, `migrate:refresh`, `migrate:reset`, `migrate:rollback`, `db:wipe` and `db:seed`.

### Everyday commands (in `/srv/apps/gekrafs`)

```sh
docker compose ps                                  # status and health
docker compose logs -f app                         # application and web server logs
docker compose exec app php artisan about
docker compose exec app php artisan migrate:status
docker compose exec app php artisan down           # maintenance mode (a rebuild ends it)
docker compose exec app php artisan up
docker compose up -d --build                       # rebuild and restart after a change
```

User files live in two Docker volumes, which survive rebuilds:

| Volume (project `gekrafs`) | Path in the container | Contents |
|---|---|---|
| `gekrafs_uploads` | `/var/www/html/public/uploads` | images uploaded in the admin (events, news, article images) |
| `gekrafs_storage` | `/var/www/html/storage/app` | Laravel's private storage (currently empty) |

Check the real names with `docker volume ls` if the deploy script uses another project name.

Backup of the database:

```sh
docker exec mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction --routines --events <DB_NAME>' > ~/backups/gekrafs-$(date +%F).sql
```

## Moving the data from the old server

Never put a dump inside the repository folder: it must stay out of Git and out of the image.
`*.sql` is ignored by Git and by the Docker build, but keep dumps in your home folder anyway
(for example `~/gekrafs.sql`).

1. **Put the old site in maintenance mode**, so nothing changes during the move. In the old
   site's folder:

   ```sh
   php artisan down
   ```

2. **Export the database on the old server:**

   ```sh
   mysqldump --single-transaction --routines --events --default-character-set=utf8mb4 \
     -u <OLD_DB_USER> -p admin_gekrafs > ~/gekrafs.sql
   ```

   Do not add `--databases`: the dump must not contain `CREATE DATABASE` or `USE`, so it can be
   loaded into a database with another name. Copy it to the new server, outside `/srv/apps`:

   ```sh
   scp ~/gekrafs.sql ario@84.244.137.24:~/gekrafs.sql
   ```

3. **Stop the app on the new server**, so it doesn't write to the database during the import:

   ```sh
   cd /srv/apps/gekrafs && docker compose stop app
   ```

   **Empty database required for some dumps.** `mysqldump` writes `DROP TABLE IF EXISTS` before
   each table by default, so it replaces the tables the first start created. A dump without those
   lines, like a phpMyAdmin export with default settings, fails with "Table ... already exists".
   In that case, empty the target database first:

   ```sh
   grep -c 'DROP TABLE IF EXISTS' ~/gekrafs.sql    # 0 means: empty the database first
   docker exec mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot -e "DROP DATABASE <DB_NAME>; CREATE DATABASE <DB_NAME> CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"'
   ```

   Dropping the database keeps the user and its grants. Only do this on the new server.

4. **Import:**

   ```sh
   docker exec -i mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot <DB_NAME>' < ~/gekrafs.sql
   ```

5. **Start the app.** Only migrations that are newer than the dump run:

   ```sh
   docker compose start app
   docker compose logs app | grep -iE 'migrat|nothing'    # expect "Nothing to migrate" if the code is unchanged
   ```

6. **Copy the uploaded files.** On the old (Plesk) server the uploads are in the site's
   `public/uploads` folder, and Laravel's private files in `storage/app`:

   ```sh
   # old server
   tar -C <OLD_SITE>/public/uploads -czf ~/gekrafs-uploads.tgz .
   tar -C <OLD_SITE>/storage/app -czf ~/gekrafs-storage.tgz .
   scp ~/gekrafs-*.tgz ario@84.244.137.24:~/

   # new server: unpack into the volumes, owned by www-data (uid 33)
   docker run --rm -v gekrafs_uploads:/dest -v ~/gekrafs-uploads.tgz:/src.tgz:ro alpine \
     sh -c 'tar -xzf /src.tgz -C /dest && chown -R 33:33 /dest'
   docker run --rm -v gekrafs_storage:/dest -v ~/gekrafs-storage.tgz:/src.tgz:ro alpine \
     sh -c 'tar -xzf /src.tgz -C /dest && chown -R 33:33 /dest'
   ```

7. **Compare row counts** on the old and the new server:

   ```sh
   # old server
   mysql -u <OLD_DB_USER> -p admin_gekrafs -e "SELECT (SELECT COUNT(*) FROM users) AS users, (SELECT COUNT(*) FROM events) AS events, (SELECT COUNT(*) FROM posts) AS posts, (SELECT COUNT(*) FROM migrations) AS migrations"
   # new server
   docker exec mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot <DB_NAME> -e "SELECT (SELECT COUNT(*) FROM users) AS users, (SELECT COUNT(*) FROM events) AS events, (SELECT COUNT(*) FROM posts) AS posts, (SELECT COUNT(*) FROM migrations) AS migrations"'
   ```

   `sessions` and `cache` will differ: Laravel deletes expired sessions by itself.
   Also check that the number of files matches:
   `find <OLD_SITE>/public/uploads -type f | wc -l` on the old server against
   `docker compose exec app find public/uploads -type f | wc -l` on the new one.

Then point the DNS of `gekrafs.nl` to the new server, check the site, log in to `/admin`, and
delete the dump and the archives (`rm ~/gekrafs.sql ~/gekrafs-*.tgz`) on both servers.
