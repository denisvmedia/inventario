-- A longer VARCHAR(n) loses no value, but a statement the previous release
-- prepared reads a column whose type changed.
ALTER TABLE "widgets" ALTER COLUMN "name" TYPE VARCHAR(100);
