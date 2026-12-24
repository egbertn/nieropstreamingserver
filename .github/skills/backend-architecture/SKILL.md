---
name: backend-architecture
description: Apply this repository's ASP.NET Core, C#, and SQLite architecture when changing the streaming backend.
---

# Backend architecture

## Assets

- Prefer SVG for vector graphics, icons, logos, and illustrations.
- Prefer AVIF or WebP for photographic images.
- Avoid PNG and JPEG unless technically justified.

## C# and .NET

- Use the target framework and existing SDK versions from the project files. Preserve nullable reference types and implicit usings, and use modern C# supported by the target framework.
- Follow the existing project boundaries: `src/Streaming` contains the ASP.NET Core server and `tests/Streaming.Tests` contains the xUnit tests. Keep database concerns in the existing storage service unless a separate migration component is needed for clarity.
- Prefer ASP.NET Core Minimal APIs. Add routes to `Program.cs` or the existing owning module, keep handlers focused, and move reusable domain behavior into services instead of adding controllers.
- Prefer framework and BCL functionality over new NuGet dependencies. Add a package only when the framework does not provide a suitable solution and its runtime, trimming, and Native AOT impact is justified.
- Use async APIs for I/O, pass `CancellationToken` through database, HTTP, stream, and other cancellable operations, and avoid loading or materializing data that the database can filter or aggregate.
- Keep JSON as UTF-8 bytes or streams when possible. Use `System.Text.Json` stream and byte APIs instead of decoding JSON into a string and re-encoding it.
- Follow the existing explicit response, validation, and error-handling patterns. Do not silently swallow exceptions or return success-shaped fallback values for failures.

### Variable declarations

- Prefer explicit types for local variables over `var`; for example, `MyClass variable = new();`.
- Use `var` only where an explicit type would be substantially less readable, such as a LINQ or anonymous-type result.

## SQLite

### Persistence strategy

- Use SQLite through `Microsoft.Data.Sqlite` and plain, parameterized SQL. `AuditStorage` is the current ownership boundary for the catalogue and audit database.
- Do not introduce Entity Framework Core, a `DbContext`, EF migrations, or an ORM. This application uses a small, long-lived local SQLite database whose access patterns are simple and explicit; plain SQL keeps schema changes, queries, indexes, data conversions, and transaction boundaries visible and reviewable.
- The server is published as a self-contained, trimmed single-file executable. Avoiding EF also avoids its ORM/runtime-model and tooling footprint, and keeps database behavior compatible with the application's small deployment and startup profile. Do not add EF merely for convenience.
- Store timestamps as UTC ISO-8601 (`DateTime.ToString("O")`), identifiers as SQLite `INTEGER`/C# `long`, JSON as `TEXT`, and binary content as `BLOB`.
- Enable foreign keys for every connection. Do not rely on one connection's setting carrying over to another.
- Use `SqliteCommand.Parameters` for every value supplied by callers, configuration, or files. Never build value literals by string interpolation or concatenation.
- Keep table and column identifiers static in SQL. If a helper receives a schema identifier, constrain it to an internal allowlist rather than passing arbitrary text to the database.
- Use `DBNull.Value` for SQL `NULL`; do not hand nullable values directly to provider parameters.
- Dispose connections, commands, transactions, and readers asynchronously where supported.
- Use a transaction for every multi-statement operation that must succeed atomically. Explicitly assign the transaction to each command, commit only after all work succeeds, and roll back on failure rather than leaving partial state.
- Add indexes for actual lookup and ordering patterns, not speculatively. Keep unique constraints and foreign-key delete behavior explicit in the schema.

### Migrations

- Schema initialization must migrate from any supported database version to the current version at application startup, before the database is queried by other services.
- Model the schema with ordered, forward-only migrations and `PRAGMA user_version` as the authoritative schema version. Give every migration an immutable integer version; never edit or reorder an applied migration.
- Keep migration SQL in a dedicated migration component or ordered migration resource list, rather than continuing to scatter `CREATE TABLE IF NOT EXISTS` and `EnsureColumn` checks through normal storage operations.
- The initial migration creates the complete baseline schema for an empty database. Later migrations describe only the change from one version to the next.
- Apply pending migrations in ascending order. For each migration:
  1. Begin a transaction.
  2. Apply the migration's explicit DDL and any required data transformation.
  3. Set `PRAGMA user_version` to that migration's version.
  4. Commit only after the schema and version are consistent.
- If the database version is newer than the application supports, fail startup with a clear error. Never attempt destructive downgrade or silently ignore unknown schema versions.
- If the initial bootstrap encounters an older database without `user_version`, migrate or infer that legacy schema deliberately once, then assign the correct version. Do not permanently use `PRAGMA table_info` probing as the migration mechanism.
- Migrations must preserve existing data. For SQLite changes that require a table rebuild, create the replacement table, copy and transform data explicitly, recreate indexes, swap tables, and verify foreign keys inside the transaction. Do not rely on `DROP` and recreate without a data-copy plan.
- Keep migrations deterministic and safe for the supported upgrade paths. Prefer SQLite-supported `ADD COLUMN`, index, trigger, and table-copy operations where appropriate; never assume SQLite implements all `ALTER TABLE` operations used by other databases.
- Do not combine application behavior changes with migration SQL. Seed data should be separately versioned and migration behavior must not overwrite user choices.
- A migration failure must be visible and stop startup. Do not log the error and continue with a partially migrated schema.
- If a schema change needs backup, lock, or other operational handling, document the reason and the recovery step in the migration code or related documentation.

### Database verification

- Add a focused test for every migration that:
  - creates a database at the previous supported version with representative existing rows;
  - applies the pending migration through the same startup path as production;
  - verifies the new schema, preserved/transformed data, `PRAGMA user_version`, and required constraints/indexes;
  - reruns initialization and confirms the process is safe;
  - runs `PRAGMA foreign_key_check` when foreign-key relationships are affected.
- Keep tests on temporary database files rather than a shared database. Cover both an empty database and an upgrade from the immediately previous version.
- Verify that application initialization selects an appropriate journal mode and fails safely before opening the database to requests if migration cannot complete.

## Tests and verification

- Add or update focused tests for behavior changes in `tests/Streaming.Tests`, following the existing xUnit patterns.
- Run the narrowest relevant test or build command after C# changes.
- For schema changes, additionally run the migration-upgrade tests and report any validation that could not be run.
