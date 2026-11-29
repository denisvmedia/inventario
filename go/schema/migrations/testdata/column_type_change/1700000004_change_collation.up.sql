-- A new collation on an unchanged type. PostgreSQL changes a column's
-- collation only through ALTER COLUMN ... TYPE.
ALTER TABLE "widgets" ALTER COLUMN "note" TYPE TEXT COLLATE "C";
