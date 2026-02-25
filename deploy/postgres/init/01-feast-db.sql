-- Create the feast database and user if they don't already exist.
-- This runs automatically when the postgres container first starts.
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'feast') THEN
    CREATE ROLE feast LOGIN PASSWORD 'feast';
  END IF;
END
$$;

SELECT 'CREATE DATABASE feast OWNER feast'
  WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'feast')\gexec
