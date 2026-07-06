-- ============================================================
-- schema.sql
-- BCNF decomposition of the original StudentRecords flat table
-- Written in PostgreSQL syntax (also valid on MySQL with minor
-- notes called out in comments where behaviour differs).
-- ============================================================

-- ------------------------------------------------------------
-- Legacy flat table (kept only so Task 1.3d has something to
-- clear out with an unqualified DELETE). Not used after
-- normalization; new data goes into the tables below.
-- ------------------------------------------------------------
CREATE TABLE StudentRecords (
    student_id        INT,
    student_name      VARCHAR(100),
    department        VARCHAR(100),
    advisor_name      VARCHAR(100),
    advisor_email     VARCHAR(150),
    course_code       VARCHAR(10),
    course_name       VARCHAR(150),
    instructor_name   VARCHAR(100),
    instructor_email  VARCHAR(150),
    enrollment_year   INT,
    marks_obtained    DECIMAL(5,2)
);

-- ------------------------------------------------------------
-- Advisors
-- Resolves: transitive dependency student_id -> advisor_name ->
-- advisor_email. advisor_email now depends only on the advisor,
-- not on any student, so updating one advisor's email is a
-- single-row UPDATE instead of a multi-row edit.
-- A surrogate key (advisor_id) is used instead of advisor_name
-- as the primary key, since names are not guaranteed unique in
-- the real world; advisor_name is still constrained UNIQUE here
-- because the source data treats it as one.
-- ------------------------------------------------------------
CREATE TABLE advisors (
    advisor_id     SERIAL PRIMARY KEY,
    advisor_name   VARCHAR(100) NOT NULL UNIQUE,
    advisor_email  VARCHAR(150) NOT NULL UNIQUE
);

-- ------------------------------------------------------------
-- Instructors
-- Resolves: partial dependency course_code -> instructor_name,
-- instructor_email, and the transitive dependency
-- course_code -> instructor_name -> instructor_email.
-- ------------------------------------------------------------
CREATE TABLE instructors (
    instructor_id     SERIAL PRIMARY KEY,
    instructor_name   VARCHAR(100) NOT NULL UNIQUE,
    instructor_email  VARCHAR(150) NOT NULL UNIQUE
);

-- ------------------------------------------------------------
-- Students
-- Resolves: partial dependency student_id -> student_name,
-- department, advisor_name (these depended only on student_id,
-- not on the full composite key (student_id, course_code)).
-- Deleting a student's last course no longer deletes the
-- student's own record, because the record lives here now.
-- ------------------------------------------------------------
CREATE TABLE students (
    student_id    INT PRIMARY KEY,
    student_name  VARCHAR(100) NOT NULL,
    department    VARCHAR(100) NOT NULL,
    advisor_id    INT,
    FOREIGN KEY (advisor_id) REFERENCES advisors(advisor_id)
        ON DELETE SET NULL ON UPDATE CASCADE
);

-- ------------------------------------------------------------
-- Courses
-- Resolves: partial dependency course_code -> course_name,
-- instructor_name (independent of student_id).
-- Inserting a new course no longer requires a student to
-- already exist, since course data is no longer trapped
-- inside a student-course row.
-- ------------------------------------------------------------
CREATE TABLE courses (
    course_code    VARCHAR(10) PRIMARY KEY,
    course_name    VARCHAR(150) NOT NULL,
    instructor_id  INT,
    FOREIGN KEY (instructor_id) REFERENCES instructors(instructor_id)
        ON DELETE SET NULL ON UPDATE CASCADE
);

-- ------------------------------------------------------------
-- Enrollments (associative/junction table)
-- Holds only the attributes that genuinely depend on the FULL
-- composite key (student_id, course_code): enrollment_year and
-- marks_obtained. No partial or transitive dependency remains.
-- DEFAULT enrollment_year uses a fixed constant per the brief;
-- swap in CURRENT_DATE-derived logic at the application layer
-- if a rolling "this year" default is needed.
-- ------------------------------------------------------------
CREATE TABLE enrollments (
    student_id       INT NOT NULL,
    course_code      VARCHAR(10) NOT NULL,
    enrollment_year  INT NOT NULL DEFAULT 2026,
    marks_obtained   DECIMAL(5,2) CHECK (marks_obtained BETWEEN 0 AND 100),
    PRIMARY KEY (student_id, course_code),
    FOREIGN KEY (student_id) REFERENCES students(student_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    FOREIGN KEY (course_code) REFERENCES courses(course_code)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CHECK (enrollment_year BETWEEN 2000 AND 2100)
);
