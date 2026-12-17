-- The table the other fixtures rename. A rename of an object the same file
-- creates breaks no deployed reader, so the create stays in a file of its own.
CREATE TABLE "widgets" (
  "id" TEXT PRIMARY KEY,
  "name" VARCHAR(50) NOT NULL
);
