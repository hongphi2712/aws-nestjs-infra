-- Initialize PostgreSQL users for the application platform
-- Runs on first DB init (docker-entrypoint-initdb.d)
-- Sets up app_user (runtime) and migrator (Prisma migrations)

CREATE USER app_user WITH PASSWORD 'app_password' CREATEDB;
CREATE USER migrator WITH PASSWORD 'migrator_password' CREATEDB;

-- Permissions
GRANT ALL PRIVILEGES ON DATABASE bounty TO app_user;
GRANT ALL PRIVILEGES ON DATABASE bounty TO migrator;

-- Grant schema permissions (run after migration)
-- GRANT USAGE ON SCHEMA public TO app_user;
-- GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_user;
