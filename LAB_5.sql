CREATE TABLE student (
    studentid NUMBER PRIMARY KEY,
    firstname VARCHAR2(50),
    lastname VARCHAR2(50),
    registrationdate DATE,
    createdby VARCHAR2(50),
    createddate DATE
);

CREATE TABLE course (
    courseno NUMBER PRIMARY KEY,
    description VARCHAR2(100),
    cost NUMBER,
    prerequisite NUMBER
);

CREATE TABLE instructor (
    instructorid NUMBER PRIMARY KEY,
    firstname VARCHAR2(50),
    lastname VARCHAR2(50)
);

CREATE TABLE class (
    classid NUMBER PRIMARY KEY,
    courseno NUMBER REFERENCES course(courseno),
    instructorid NUMBER REFERENCES instructor(instructorid),
    capacity NUMBER,
    so_sv NUMBER DEFAULT 0 -- Cần cho bài tập Trigger[cite: 1]
);

CREATE TABLE enrollment (
    studentid NUMBER REFERENCES student(studentid),
    classid NUMBER REFERENCES class(classid),
    enrolldate DATE,
    finalgrade NUMBER,
    PRIMARY KEY (studentid, classid)
);


CREATE TABLE NOTIFICATION_LOG (
    LOG_ID NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    NGUOI_NHAN VARCHAR2(50),
    NOI_DUNG   VARCHAR2(500),
    LOAI       VARCHAR2(20),
    THOI_GIAN  DATE DEFAULT SYSDATE
);

CREATE TABLE ddl_audit_log (
    log_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_type VARCHAR2(30),
    object_name VARCHAR2(128),
    event_time DATE DEFAULT SYSDATE
);

ALTER TABLE NOTIFICATION_LOG ADD (LOAI VARCHAR2(20));
-- Thêm môn học (có môn tiên quyết)
INSERT INTO course VALUES (100, 'SQL Basic', 500, NULL);
INSERT INTO course VALUES (101, 'PL/SQL Advance', 800, 100);

-- Thêm giảng viên
INSERT INTO instructor VALUES (1, 'Thay', 'Ba');

-- Thêm lớp học
INSERT INTO class (classid, courseno, instructorid, capacity) VALUES (10, 100, 1, 30);
INSERT INTO class (classid, courseno, instructorid, capacity) VALUES (11, 101, 1, 25);

-- Thêm sinh viên
INSERT INTO student (studentid, firstname, lastname) VALUES (1, 'Nguyen', 'An');
INSERT INTO student (studentid, firstname, lastname) VALUES (2, 'Tran', 'Binh');

-- Đăng ký học (Enrollment)
INSERT INTO enrollment (studentid, classid, enrolldate, finalgrade) VALUES (1, 10, SYSDATE-10, 90);
INSERT INTO enrollment (studentid, classid, enrolldate, finalgrade) VALUES (2, 10, SYSDATE-10, 45);

COMMIT;

-- Câu 1.1: Kiểm tra học vượt[cite: 2]
CREATE OR REPLACE VIEW vw_prerequisite_check AS
SELECT s.studentid, s.firstname || ' ' || s.lastname AS ho_ten,
       co.description AS ten_mon, tq.description AS ten_mon_tq
FROM enrollment e
JOIN student s ON e.studentid = s.studentid
JOIN class cl ON e.classid = cl.classid
JOIN course co ON cl.courseno = co.courseno
JOIN course tq ON co.prerequisite = tq.courseno
WHERE co.prerequisite IS NOT NULL
AND NOT EXISTS (
    SELECT 1 FROM enrollment e2 JOIN class cl2 ON e2.classid = cl2.classid
    WHERE e2.studentid = s.studentid AND cl2.courseno = co.prerequisite AND e2.finalgrade IS NOT NULL
);

-- Câu 1.2: Hiệu suất giảng dạy (RANK/DENSE_RANK)[cite: 2]
CREATE OR REPLACE VIEW vw_instructor_performance AS
SELECT i.instructorid, i.firstname || ' ' || i.lastname AS ho_ten,
       COUNT(e.studentid) AS tong_sv,
       ROUND(AVG(e.finalgrade), 2) AS diem_tb,
       DENSE_RANK() OVER (ORDER BY AVG(e.finalgrade) DESC NULLS LAST) AS hang_diem_tb,
       RANK() OVER (ORDER BY COUNT(e.studentid) DESC) AS hang_so_sv
FROM instructor i
LEFT JOIN class cl ON i.instructorid = cl.instructorid
LEFT JOIN enrollment e ON cl.classid = e.classid
GROUP BY i.instructorid, i.firstname, i.lastname;


CREATE OR REPLACE PROCEDURE log_notification (
    p_nguoi_nhan IN VARCHAR2, 
    p_noi_dung   IN VARCHAR2, 
    p_loai       IN VARCHAR2 DEFAULT 'INFO'
) IS
    PRAGMA AUTONOMOUS_TRANSACTION; -- Giúp ghi log mà không ảnh hưởng transaction chính
BEGIN
    INSERT INTO notification_log (nguoi_nhan, noi_dung, loai)
    VALUES (p_nguoi_nhan, p_noi_dung, p_loai);
    COMMIT;
END;
/

-- Câu 2.2: Package Quản lý sinh viên (SPEC & BODY)[cite: 2]
CREATE OR REPLACE PACKAGE pkg_student_mgmt AS
    PROCEDURE enroll(p_sid NUMBER, p_cid NUMBER);
    FUNCTION get_student_gpa(p_sid NUMBER) RETURN NUMBER;
END pkg_student_mgmt;
/

CREATE OR REPLACE PACKAGE BODY pkg_student_mgmt AS
    PROCEDURE enroll(p_sid NUMBER, p_cid NUMBER) IS
    BEGIN
        INSERT INTO enrollment (studentid, classid, enrolldate) VALUES (p_sid, p_cid, SYSDATE);
        log_notification(USER, 'SV '||p_sid||' dang ky lop '||p_cid, 'ENROLL');
        COMMIT;
    END;
    FUNCTION get_student_gpa(p_sid NUMBER) RETURN NUMBER IS
        v_gpa NUMBER;
    BEGIN
        SELECT AVG(finalgrade) INTO v_gpa FROM enrollment WHERE studentid = p_sid;
        RETURN ROUND(v_gpa, 2);
    END;
END pkg_student_mgmt;
/

-- Câu 3.1: Compound Trigger cập nhật sĩ số (Giải quyết Mutating Table)[cite: 2]
CREATE OR REPLACE TRIGGER trg_update_class_count
FOR INSERT OR DELETE ON enrollment
COMPOUND TRIGGER
    TYPE t_ids IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    v_ids t_ids; v_idx PLS_INTEGER := 0;
    AFTER EACH ROW IS
    BEGIN
        v_idx := v_idx + 1;
        v_ids(v_idx) := CASE WHEN INSERTING THEN :NEW.classid ELSE :OLD.classid END;
    END AFTER EACH ROW;
    AFTER STATEMENT IS
    BEGIN
        FOR i IN 1..v_idx LOOP
            UPDATE class SET so_sv = (SELECT COUNT(*) FROM enrollment WHERE classid = v_ids(i))
            WHERE classid = v_ids(i);
        END LOOP;
    END AFTER STATEMENT;
END;
/
-- Câu 3.3: DDL Trigger[cite: 2]
CREATE OR REPLACE TRIGGER trg_ddl_audit
AFTER DDL ON SCHEMA
DECLARE
    PRAGMA AUTONOMOUS_TRANSACTION;
BEGIN
    INSERT INTO ddl_audit_log (event_type, object_type, object_name, event_time, current_usr)
    VALUES (ORA_SYSEVENT, ORA_DICT_OBJ_TYPE, ORA_DICT_OBJ_NAME, SYSDATE, USER);
    COMMIT;
END;
/

-- Bật lại trigger
ALTER TRIGGER TRG_DDL_AUDIT ENABLE;

-- Câu 3.5: Trigger WHEN - Tự động cấp chứng chỉ khi điểm >= 50[cite: 2]
CREATE OR REPLACE TRIGGER trg_auto_certificate
AFTER UPDATE OF finalgrade ON enrollment
FOR EACH ROW
WHEN (NEW.finalgrade >= 50)
DECLARE
    v_courseno NUMBER;
BEGIN
    SELECT courseno INTO v_courseno FROM class WHERE classid = :NEW.classid;
    INSERT INTO certificate (studentid, courseno, cap_cc, loai)
    VALUES (:NEW.studentid, v_courseno, SYSDATE, 
           CASE WHEN :NEW.finalgrade >= 90 THEN 'EXCELLENT' ELSE 'PASS' END);
END;
/
