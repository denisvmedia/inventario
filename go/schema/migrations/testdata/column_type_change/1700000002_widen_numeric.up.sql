-- A new NUMERIC(p,s) precision, in the USING form the generator writes for
-- a cast.
ALTER TABLE "widgets" ALTER COLUMN "price" TYPE NUMERIC(12,2) USING "price"::NUMERIC(12,2);
