# Student Records Database — Normalization and Design Notes

## 1. The Problem With the Original Table

The starting point was a single flat table:

```
StudentRecords(student_id, student_name, department, advisor_name, advisor_email,
               course_code, course_name, instructor_name, instructor_email,
               enrollment_year, marks_obtained)
```

with composite key `(student_id, course_code)`.

Three known functional dependencies were given:

- `advisor_name -> advisor_email`
- `instructor_name -> instructor_email`
- `course_code -> course_name, instructor_name, instructor_email`

Two more can be read directly off the composite key and the real-world meaning of the columns:

- `student_id -> student_name, department, advisor_name`
- `(student_id, course_code) -> enrollment_year, marks_obtained`

### 1.1a — Partial and Transitive Dependencies

**Partial dependencies** (an attribute depends on only part of the composite key, not the whole thing):

- `student_id -> student_name, department, advisor_name, advisor_email` — all four depend only on `student_id`, not on `course_code`.
- `course_code -> course_name, instructor_name, instructor_email` — all three depend only on `course_code`, not on `student_id`.

**Transitive dependencies** (a non-key attribute depends on another non-key attribute, which depends on the key):

- `student_id -> advisor_name -> advisor_email` — `advisor_email` depends on `advisor_name`, and `advisor_name` depends on `student_id`, not the other way around.
- `course_code -> instructor_name -> instructor_email` — same pattern for instructors.

`enrollment_year` and `marks_obtained` are the only attributes that genuinely need the *full* composite key `(student_id, course_code)` — they describe a specific student's specific enrollment in a specific course, not the student or course in isolation.

These dependencies explain the anomalies described in the brief:

- **Update anomaly**: because `advisor_email` is copied once per enrollment row, changing an advisor's email means updating every row for every student that advisor has.
- **Delete anomaly**: because student attributes and course attributes live in the same row, deleting a student's only enrollment deletes their identity too.
- **Insert anomaly**: because course attributes only exist attached to an enrollment row, a course can't be recorded before at least one student enrolls in it.

### 1.1b — BCNF Decomposition

| Table | Primary Key | Foreign Key(s) | Resolves |
|---|---|---|---|
| `advisors` | `advisor_id` | — | Transitive dependency `student_id -> advisor_name -> advisor_email`; update anomaly on advisor email |
| `instructors` | `instructor_id` | — | Transitive dependency `course_code -> instructor_name -> instructor_email`; update anomaly on instructor email |
| `students` | `student_id` | `advisor_id -> advisors.advisor_id` | Partial dependency `student_id -> student_name, department, advisor_name`; delete anomaly (student no longer disappears when their last enrollment is removed) |
| `courses` | `course_code` | `instructor_id -> instructors.instructor_id` | Partial dependency `course_code -> course_name, instructor_name`; insert anomaly (a course can now exist with zero enrolled students) |
| `enrollments` | `(student_id, course_code)` | `student_id -> students.student_id`, `course_code -> courses.course_code` | Holds only the attributes (`enrollment_year`, `marks_obtained`) that depend on the full composite key |

Every determinant in every table above is a candidate key of that table (`advisor_id` in `advisors`, `instructor_id` in `instructors`, `student_id` in `students`, `course_code` in `courses`, and the composite `(student_id, course_code)` in `enrollments`), so the decomposition is in BCNF.

**Design note on surrogate keys**: `advisor_name` and `instructor_name` were used as the natural determinants in the given dependencies, but names are a poor real-world primary key choice since two different people can share a name. `advisor_id` and `instructor_id` are used as surrogate primary keys instead, with `UNIQUE` constraints on the name and email columns to preserve the original functional dependencies (`advisor_name -> advisor_email` still holds because both are unique per row).

### 1.1c — Data Integrity Check

| Integrity Type | Status | Reason |
|---|---|---|
| Entity integrity | Satisfied | Every table has a declared primary key, and primary key columns are never nullable, so no row can be duplicated or ambiguous. |
| Referential integrity | Satisfied | `students.advisor_id`, `courses.instructor_id`, and both foreign keys in `enrollments` reference the primary keys of their parent tables, with `ON DELETE`/`ON UPDATE` behaviour defined for each. |
| Domain integrity | Satisfied | Columns use appropriate types (`INT`, `VARCHAR` with sensible lengths, `DECIMAL(5,2)` for marks) and `CHECK (marks_obtained BETWEEN 0 AND 100)` restricts the value domain. |
| User-defined integrity | Satisfied | Business rules are enforced via `CHECK` constraints, e.g. `enrollment_year BETWEEN 2000 AND 2100`, and `UNIQUE` constraints on advisor/instructor names and emails to preserve the original functional dependencies. |

No violations were introduced by the decomposition, since every anomaly-causing dependency was moved into a table where it is the sole determinant.

## 2. Design Decisions

- **Surrogate keys for advisors/instructors** (`advisor_id`, `instructor_id`) rather than using the name directly as a primary key, for the reason explained above. `SERIAL` (PostgreSQL) auto-increments this; on MySQL, swap to `INT AUTO_INCREMENT`.
- **Nullable foreign keys with `ON DELETE SET NULL`** on `students.advisor_id` and `courses.instructor_id` — losing an advisor or instructor shouldn't cascade into deleting students or courses; it should just leave that link unassigned.
- **`ON DELETE CASCADE` on `enrollments`** — an enrollment record only makes sense in the context of an existing student and course, so if either parent is removed, the dependent enrollment rows should go with it.
- **`DECIMAL(5,2)` for marks_obtained** instead of `FLOAT`, to avoid floating-point rounding surprises on percentage-style scores.
- **`CHECK` constraints** used for both `marks_obtained` (0-100) and `enrollment_year` (2000-2100) as the user-defined integrity layer, rather than relying on application code alone.
- **The legacy `StudentRecords` table is retained** in `schema.sql` purely so Task 1.3d has a real table to run an unqualified `DELETE` against; it is not used by the normalized queries.

## 3. Transaction Analysis (Task 1.5)

**1.5a — Course transfer transaction**: wraps the delete-then-insert (moving a student from `CS101` to `CS404`) in `BEGIN` / `COMMIT`, with the expectation that the calling application issues `ROLLBACK` instead of `COMMIT` if the `INSERT` fails (for example, because `CS404` doesn't exist and the foreign key constraint rejects the row). This keeps the two statements atomic — the student is never left enrolled in neither course, nor double-enrolled.

**1.5b — Non-repeatable read**: one transaction reads `marks_obtained`, a second transaction updates and commits that value, and the first transaction's second read of the same row returns something different before it has committed. This is a **non-repeatable read**. The minimum isolation level that prevents it is **REPEATABLE READ** (SERIALIZABLE also prevents it, but REPEATABLE READ is the minimum).

**1.5c — Phantom read / lost update on a count**: two transactions both read the same enrollment count, both conclude there's capacity, and both insert — together overshooting the course limit. This is a **phantom read** (new rows appearing that invalidate a decision made from an earlier aggregate read). The isolation level that guarantees prevention per the SQL standard is **SERIALIZABLE**.

**1.5d — MVCC snapshot behavior**: under MVCC, the outcome depends on isolation level. At **READ COMMITTED**, a re-read after the concurrent write commits will show the new value, because each statement takes a fresh snapshot. At **REPEATABLE READ**/snapshot isolation (or **SERIALIZABLE**), the re-read still shows the old value, because the transaction's entire lifetime is pinned to the snapshot that existed when it began — MVCC keeps the earlier row version around for exactly this purpose rather than overwriting it in place. The trade-off of running at that stronger snapshot level is that long-running transactions can see increasingly stale data for their whole duration, older row versions must be retained longer (adding storage/vacuum overhead in engines like PostgreSQL), and concurrent writers may encounter serialization conflicts that require retrying the transaction.
