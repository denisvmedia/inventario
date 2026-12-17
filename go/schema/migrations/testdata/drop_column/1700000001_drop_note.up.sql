-- The previous release's pods still read and write "note" during a rolling
-- upgrade, and the values are gone.
ALTER TABLE "widgets" DROP COLUMN "note";
