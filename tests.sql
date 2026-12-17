\set ON_ERROR_STOP on
-- Запуск psql в отдельной учебной БД после init.sql от postgres.
SELECT current_database(), current_user, version();
SELECT rolname, rolcanlogin, rolinherit, rolsuper, rolbypassrls FROM pg_roles
WHERE rolname IN ('app_reader','app_writer','app_owner','auditor','ddl_admin','dml_admin','security_admin');
-- Состав членства (17 назначений в исходной базе).
SELECT member::regrole AS login_role,roleid::regrole AS granted_role,inherit_option,set_option
FROM pg_auth_members
WHERE roleid::regrole::text IN ('app_reader','app_writer','app_owner','auditor','ddl_admin','dml_admin','security_admin')
ORDER BY 1,2;
-- Тестовые строки, только синтетические записи. Пары FK должны существовать.
SET ROLE network_1_writer;
INSERT INTO app.medicine(medicine_id,partners_id,company_id,name,kol,date,status)
VALUES(900001,1,1,'JIT_TEST_1',10,CURRENT_DATE,'В наличии'),
      (900002,1,1,'JIT_TEST_2',10,CURRENT_DATE,'В наличии')
RETURNING medicine_id,name;
\set ON_ERROR_STOP off
-- Ожидается 42501: нет временной привилегии.
DELETE FROM app.medicine WHERE medicine_id=900001 AND name='JIT_TEST_1' RETURNING medicine_id,name;
-- Ожидается отказ для неподдерживаемой операции/TTL.
SELECT app.request_temp_privilege('other_operation',1);
SELECT app.request_temp_privilege('delete_medicine',16);
\set ON_ERROR_STOP on
SELECT app.request_temp_privilege('delete_medicine',1) AS expires_at;
DELETE FROM app.medicine WHERE medicine_id=900001 AND name='JIT_TEST_1' RETURNING medicine_id,name;
SELECT pg_sleep(61);
\set ON_ERROR_STOP off
-- Ожидается 42501: срок истек.
DELETE FROM app.medicine WHERE medicine_id=900002 AND name='JIT_TEST_2' RETURNING medicine_id,name;
-- Попытка продлить GUC без нового запроса: ожидается 42501.
SELECT set_config('app.temp_privilege_until',(clock_timestamp()+interval '10 minutes')::text,false);
DELETE FROM app.medicine WHERE medicine_id=900002 AND name='JIT_TEST_2' RETURNING medicine_id,name;
-- Запись в защищенный журнал: ожидается отказ.
INSERT INTO audit.temp_access_log(request_time,caller_role,login_role,operation,expires_at,backend_pid,ticket_hash)
VALUES(clock_timestamp(),current_user,session_user,'delete_medicine',clock_timestamp()+interval '1 minute',pg_backend_pid(),'\x00'::bytea);
\set ON_ERROR_STOP on
RESET ROLE;
SELECT request_time,caller_role,operation,expires_at,expires_at>clock_timestamp() AS active
FROM audit.temp_access_log ORDER BY request_id DESC;
SELECT log_id,table_name,operation,changed_by,changed_at,old_data->>'medicine_id' AS medicine_id
FROM audit.row_change_log WHERE old_data->>'medicine_id'='900001';
SELECT medicine_id,name FROM app.medicine WHERE medicine_id IN (900001,900002);
-- Удалить оставшуюся тестовую строку только после проверки, администратором.
DELETE FROM app.medicine WHERE medicine_id=900002 AND name='JIT_TEST_2';
-- RLS: проверка чужого сегмента и подмены GUC, ожидается 0.
SET ROLE network_1_writer;
SELECT set_config('app.segment_id','2',false);
SELECT company_id,network_id FROM app.companies WHERE network_id=2;
SELECT app.set_session_ctx(1,NULL);
SELECT company_id,network_id FROM app.companies_public;
SELECT network_id,status,total_medicines,total_quantity FROM app.medicine_reports;
RESET ROLE;
-- Сравнение CHECK/триггера (EXPLAIN ANALYZE исполняет INSERT).
BEGIN;
EXPLAIN (ANALYZE,BUFFERS) INSERT INTO app.check_test(status,kol)
SELECT 'В НАЛИЧИИ',i FROM generate_series(1,10000) AS g(i);
ROLLBACK;
BEGIN;
EXPLAIN (ANALYZE,BUFFERS) INSERT INTO app.trigger_test(status,kol)
SELECT 'В НАЛИЧИИ',i FROM generate_series(1,10000) AS g(i);
ROLLBACK;
-- Контрольный план без RLS только в изолированной тестовой базе; откат.
BEGIN;
ALTER TABLE app.medicine DISABLE ROW LEVEL SECURITY;
ALTER TABLE app.companies DISABLE ROW LEVEL SECURITY;
SET LOCAL ROLE network_1_writer;
EXPLAIN (ANALYZE,BUFFERS)
SELECT c.name,count(m.medicine_id) FROM app.companies c JOIN app.medicine m USING(company_id)
WHERE c.network_id=1 GROUP BY c.name;
EXPLAIN (ANALYZE,BUFFERS)
SELECT m.medicine_id,m.name,m.status FROM app.medicine m JOIN app.companies c USING(company_id)
WHERE c.network_id=1 AND m.status='Закончился';
ROLLBACK;
SET ROLE network_1_writer;
EXPLAIN (ANALYZE,BUFFERS)
SELECT c.name,count(m.medicine_id) FROM app.companies c JOIN app.medicine m USING(company_id)
WHERE c.network_id=1 GROUP BY c.name;
EXPLAIN (ANALYZE,BUFFERS)
SELECT m.medicine_id,m.name,m.status FROM app.medicine m JOIN app.companies c USING(company_id)
WHERE c.network_id=1 AND m.status='Закончился';
RESET ROLE;
-- Сравнение индекса в откатываемой транзакции.
BEGIN;
DROP INDEX app.idx_medicine_company_status;
SET LOCAL ROLE network_1_writer;
EXPLAIN (ANALYZE,BUFFERS)
SELECT m.medicine_id,m.name,m.status FROM app.medicine m JOIN app.companies c USING(company_id)
WHERE c.network_id=1 AND m.status='Закончился';
ROLLBACK;
-- Архивирование в транзакции без постоянного изменения данных.
BEGIN;
SELECT audit.backup_audit_logs(0);
SELECT count(*) AS archive_count FROM audit.row_change_log_archive;
ROLLBACK;
-- Проверка явного логирования имитированного login-сеанса.
SET SESSION AUTHORIZATION network_1_writer;
SELECT audit.connection(session_user::text);
RESET SESSION AUTHORIZATION;
SELECT login_time,username,client_ip FROM audit.login_log ORDER BY log_id DESC LIMIT 1;
-- Позитивная проверка бизнес-функций под ролью своей сети; откат.
BEGIN;
SET LOCAL ROLE network_1_writer;
SELECT app.create_medicine(1,1,'JIT_FUNC_TEST',1,'В наличии');
SELECT app.update_license_date(licenses_id, GREATEST(end_date,CURRENT_DATE)+365)
FROM app.licensee ORDER BY licenses_id LIMIT 1;
ROLLBACK;
-- WITH CHECK OPTION/RLS: чужая сеть; ожидается отказ.
SET ROLE network_1_writer;
\set ON_ERROR_STOP off
INSERT INTO app.companies_public(company_id,name,address,phone,website,network_id)
VALUES(901002,'CHECK_OPTION_TEST','Учебный адрес','000000','https://example.invalid',2);
\set ON_ERROR_STOP on
RESET ROLE;
-- Маскирование: синтетическое изменение и проверка без раскрытия исходных ПДн.
BEGIN;
UPDATE app.patient SET phone='000TEST' WHERE patient_id=(SELECT min(patient_id) FROM app.patient);
SELECT table_name,operation,old_data->>'phone' AS old_phone_mask,
 new_data->>'phone' AS new_phone_mask
FROM audit.row_change_log WHERE table_name='app.patient' ORDER BY log_id DESC LIMIT 1;
ROLLBACK;
-- Аудитор видит все сегменты.
SET ROLE auditor;
SELECT network_id,count(*) AS companies_count FROM app.companies GROUP BY network_id ORDER BY network_id;
RESET ROLE;
