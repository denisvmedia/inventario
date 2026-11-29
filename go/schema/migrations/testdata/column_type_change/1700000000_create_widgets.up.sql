-- The table the other fixtures alter, so the fixtures look like _sqldata:
-- a Ptah that learned the schema from earlier files would see the same
-- columns here as there.
CREATE TABLE "widgets" (
  "id" TEXT PRIMARY KEY,
  "name" VARCHAR(50) NOT NULL,
  "price" NUMERIC(10,2) NOT NULL,
  "note" TEXT
);
