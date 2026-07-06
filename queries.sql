-- ============================================================
-- queries.sql
-- All DML/DQL statements for Tasks 1.2 - 1.5
-- ============================================================


-- ================= Task 1.3a: Inserts =================

-- Two advisors
INSERT INTO advisors (advisor_name, advisor_email) VALUES
    ('Dr. Alice Mehta', 'alice.mehta@university.edu'),
    ('Dr. Ravi Kapoor', 'ravi.kapoor@university.edu');

-- Two instructors (needed so courses can reference them)
INSERT INTO instructors (instructor_name, instructor_email) VALUES
    ('Prof. Sunita Rao', 'sunita.rao@university.edu'),
    ('Prof. Daniel Wu', 'daniel.wu@university.edu');

-- Two courses
INSERT INTO courses (course_code, course_name, instructor_id) VALUES
    ('CS101', 'Introduction to Programming', 1),
    ('CS202', 'Data Structures', 2);

-- Three students
INSERT INTO students (student_id, student_name, department, advisor_id) VALUES
    (1001, 'Neha Sharma', 'Computer Science', 1),
    (1002, 'Arjun Patel', 'Computer Science', 2),
    (1003, 'Meera Iyer', 'Information Technology', 1);

-- Enrollments so the queries below have data to work with
INSERT INTO enrollments (student_id, course_code, enrollment_year, marks_obtained) VALUES
    (1001, 'CS101', 2024, 78.5),
    (1001, 'CS202', 2025, 82.0),
    (1002, 'CS101', 2024, 30.0),
    (1002, 'CS202', 2025, 91.0),
    (1003, 'CS101', 2025, 60.0);


-- ================= Task 1.3b: Update a single row via PK =================

UPDATE instructors
SET instructor_email = 'sunita.rao.new@university.edu'
WHERE instructor_id = 1;


-- ================= Task 1.3c: Delete failing enrollments only =================
-- Removes the enrollment record but leaves the student and course rows intact.

DELETE FROM enrollments
WHERE marks_obtained < 35;


-- ================= Task 1.3d: Clear the legacy flat table =================
-- DELETE (not TRUNCATE) is used here on purpose.
-- DELETE is a DML statement, so it participates in the normal
-- transaction log and honours BEGIN/ROLLBACK identically across
-- all major engines.
-- TRUNCATE's behaviour is inconsistent across engines: in MySQL,
-- TRUNCATE is treated as DDL and implicitly commits any open
-- transaction, so a ROLLBACK issued afterwards cannot undo it.
-- In PostgreSQL, TRUNCATE happens to be transactional and CAN be
-- rolled back, but relying on that engine-specific behaviour is
-- not portable. Since this is a bulk removal that should be
-- safely reversible inside a transaction on any engine, DELETE
-- without a WHERE clause is the correct, portable choice here.
DELETE FROM StudentRecords;


-- ================= Task 1.4a: IN operator =================

SELECT s.student_name, c.course_name
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
JOIN courses c ON c.course_code = e.course_code
WHERE c.course_code IN ('CS101', 'CS202', 'CS303');


-- ================= Task 1.4b: BETWEEN and IS NOT NULL =================

SELECT s.student_name, e.marks_obtained, s.advisor_id
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
WHERE e.marks_obtained BETWEEN 60 AND 85
  AND s.advisor_id IS NOT NULL;


-- ================= Task 1.4c: GROUP BY / HAVING =================

SELECT s.department,
       AVG(e.marks_obtained) AS avg_marks,
       MIN(e.marks_obtained) AS min_marks,
       MAX(e.marks_obtained) AS max_marks
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
GROUP BY s.department
HAVING AVG(e.marks_obtained) > 55;


-- ================= Task 1.4d: INNER JOIN and LEFT JOIN =================

-- INNER JOIN: only students who are actually enrolled in something
SELECT s.student_name, c.course_name, e.marks_obtained
FROM students s
INNER JOIN enrollments e ON e.student_id = s.student_id
INNER JOIN courses c ON c.course_code = e.course_code;

-- LEFT JOIN: every student appears, unenrolled students show NULL course_name
SELECT s.student_name, c.course_name, e.marks_obtained
FROM students s
LEFT JOIN enrollments e ON e.student_id = s.student_id
LEFT JOIN courses c ON c.course_code = e.course_code;


-- ================= Task 1.4e: Correlated subquery, above dept average =================

SELECT s.student_name, e.marks_obtained
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
WHERE e.marks_obtained > (
    SELECT AVG(e2.marks_obtained)
    FROM enrollments e2
    JOIN students s2 ON s2.student_id = e2.student_id
    WHERE s2.department = s.department
);


-- ================= Task 1.4f: EXCEPT set operation =================

SELECT student_id FROM enrollments WHERE enrollment_year = 2024
EXCEPT
SELECT student_id FROM enrollments WHERE enrollment_year = 2025;


-- ================= Task 1.4g: Correlated subquery, second-highest per dept =================

SELECT s.student_name, e.marks_obtained
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
WHERE 1 = (
    -- Count how many *distinct* students in the same department
    -- have strictly higher marks than this student.
    -- Exactly 1 such student means this row is the runner-up.
    SELECT COUNT(DISTINCT s2.student_id)
    FROM students s2
    JOIN enrollments e2 ON e2.student_id = s2.student_id
    WHERE s2.department = s.department
      AND e2.marks_obtained > e.marks_obtained
)
AND EXISTS (
    -- Guard against single-student departments: there must be at
    -- least one other student in the department besides this one.
    SELECT 1
    FROM students s3
    WHERE s3.department = s.department
      AND s3.student_id <> s.student_id
);


-- ================= Task 1.4h: Window functions side by side =================

SELECT s.student_name,
       s.department,
       e.marks_obtained,
       ROW_NUMBER() OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS row_num,
       RANK()       OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS rank_val,
       DENSE_RANK() OVER (PARTITION BY s.department ORDER BY e.marks_obtained DESC) AS dense_rank_val
FROM students s
JOIN enrollments e ON e.student_id = s.student_id
ORDER BY s.department, e.marks_obtained DESC;


-- ================= Task 1.5a: Transaction with rollback branch =================

BEGIN;

DELETE FROM enrollments
WHERE student_id = 1001 AND course_code = 'CS101';

INSERT INTO enrollments (student_id, course_code, enrollment_year, marks_obtained)
VALUES (1001, 'CS404', 2026, NULL);

-- If the INSERT above fails (e.g. CS404 does not exist and the FK
-- constraint rejects it), the driver/application should catch the
-- error and issue:
-- ROLLBACK;
-- Otherwise, once both statements succeed:
COMMIT;


-- ================= Task 1.5b: Concurrency anomaly - Non-Repeatable Read =================
-- Scenario: Transaction A reads marks_obtained, Transaction B updates
-- and commits that same value, Transaction A reads it again before
-- committing and sees a different value.
-- Anomaly name: NON-REPEATABLE READ.
-- Minimum isolation level that prevents it: REPEATABLE READ
-- (or SERIALIZABLE, which is strictly stronger).


-- ================= Task 1.5c: Concurrency anomaly - Phantom Read =================
-- Scenario: Two transactions both read the same enrollment COUNT for
-- a course, both conclude there is room, and both insert a new
-- enrollment row, together exceeding capacity.
-- Anomaly name: PHANTOM READ (the "read the same aggregate/count,
-- then both act on it" case is the classic phantom-read write
-- anomaly).
-- Isolation level that prevents it: SERIALIZABLE.
-- (Plain REPEATABLE READ in MySQL/InnoDB happens to block this
-- specific case via next-key locking, but the SQL standard only
-- guarantees phantom prevention at SERIALIZABLE, so that is the
-- correct minimum to cite here.)


-- ================= Task 1.5d: MVCC snapshot read =================
-- If the reporting transaction is running under READ COMMITTED, a
-- re-read of the same row after the write transaction commits will
-- return the NEW (updated) value, because READ COMMITTED takes a
-- fresh snapshot for every individual statement.
--
-- If the reporting transaction is running under REPEATABLE READ or
-- SERIALIZABLE (true snapshot isolation), the re-read will still
-- return the OLD value that was visible when the reporting
-- transaction began. This is because MVCC keeps older row versions
-- around and each transaction is shown the version that was
-- committed as of its own snapshot start time, regardless of
-- writes that commit afterward.
--
-- Isolation level that guarantees a consistent snapshot for the
-- whole transaction lifetime: REPEATABLE READ (PostgreSQL's
-- implementation, sometimes called snapshot isolation) or
-- SERIALIZABLE.
--
-- Trade-off versus a lower isolation level (e.g. READ COMMITTED):
-- the reporting transaction may see stale data for its entire
-- duration and, in some engines, long-running snapshot
-- transactions increase the work needed to retain old row
-- versions (bloat/vacuum overhead), and concurrent writers can hit
-- serialization failures that must be retried.
