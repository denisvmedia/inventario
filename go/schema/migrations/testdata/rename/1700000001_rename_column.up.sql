-- The previous release's pods still read and write "name" during a rolling
-- upgrade.
ALTER TABLE "widgets" RENAME COLUMN "name" TO "title";
