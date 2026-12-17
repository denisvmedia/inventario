-- The previous release's pods still query "widgets" during a rolling upgrade,
-- and the rows are gone.
DROP TABLE "widgets";
