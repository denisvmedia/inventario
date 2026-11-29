#!/bin/sh
set -e

echo "=== RUNNING SCHEMA MIGRATIONS ==="
echo "Database DSN: [configured]"

# Wait for database to be ready with retry mechanism
echo "Waiting for database to be ready for migrations..."
for i in $(seq 1 15); do
  status=0
  inventario db migrate up || status=$?
  if [ "$status" -eq 0 ]; then
    echo "Schema migrations completed successfully"
    exit 0
  fi
  # 3: a migration is recorded as dirty. 4: the migration history does not
  # match this release. A retry cannot change either
  # (inventario db migrate up --help).
  if [ "$status" -eq 3 ] || [ "$status" -eq 4 ]; then
    echo "Schema migrations stopped (exit $status): a retry gets the same answer; see the error above."
    exit "$status"
  fi
  echo "Attempt $i failed (exit $status), retrying in 2 seconds..."
  sleep 2
done

echo "Failed to apply schema migrations after 15 attempts"
exit 1
