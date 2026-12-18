-- РГЗ — Временные привилегии Just-In-Time Access
-- Проект: защита БД фармацевтических компаний, PostgreSQL 17.
-- Тематическая выборка из итогового init.sql и tests.sql для приложения к отчёту.
-- НЕ отдельная миграция: объекты зависят друг от друга и уже входят в init.sql.
-- Для развёртывания используйте init.sql на новой учебной БД.
-- Полная загрузка обезличенных тестовых данных находится в init.sql;
-- здесь приведены определения объектов, права и отдельные примеры проверок.

--
-- TOC entry 287 (class 1255 OID 57639)
-- Name: check_temp_privilege(); Type: FUNCTION; Schema: app; Owner: security_admin
--

CREATE FUNCTION app.check_temp_privilege() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_role NAME;
BEGIN
    v_role := COALESCE(
        NULLIF(current_setting('role'), 'none'),
        session_user::TEXT
    )::NAME;

    IF pg_has_role(v_role, 'app_writer', 'MEMBER')
       AND NOT (
           SELECT rolsuper
           FROM pg_roles
           WHERE rolname = v_role
       ) THEN

        IF NOT EXISTS (
            SELECT 1
            FROM audit.temp_access_log
            WHERE caller_role = v_role
              AND login_role = session_user
              AND operation = 'delete_medicine'
              AND backend_pid = pg_backend_pid()
              AND expires_at > clock_timestamp()
              AND expires_at = NULLIF(
                  current_setting(
                      'app.temp_privilege_until', true
                  ), ''
              )::TIMESTAMPTZ
              AND ticket_hash = sha256(convert_to(
                  current_setting(
                      'app.temp_privilege_ticket', true
                  ), 'UTF8'
              ))
        ) THEN
            RAISE EXCEPTION
            'Временная привилегия отсутствует или истекла'
            USING ERRCODE = '42501';
        END IF;

    END IF;

    RETURN OLD;
END;
$$;


ALTER FUNCTION app.check_temp_privilege() OWNER TO security_admin;

--
-- TOC entry 5180 (class 0 OID 0)
-- Dependencies: 287
-- Name: FUNCTION check_temp_privilege(); Type: COMMENT; Schema: app; Owner: security_admin
--

COMMENT ON FUNCTION app.check_temp_privilege() IS 'Проверка срока действия временной привилегии';

--
-- TOC entry 286 (class 1255 OID 57638)
-- Name: request_temp_privilege(text, integer); Type: FUNCTION; Schema: app; Owner: security_admin
--

CREATE FUNCTION app.request_temp_privilege(operation_name text, duration_min integer) RETURNS timestamp with time zone
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'pg_temp'
    AS $$
DECLARE
    v_role NAME;
    v_now TIMESTAMPTZ;
    v_expires TIMESTAMPTZ;
    v_ticket TEXT;
BEGIN
    v_role := COALESCE(
        NULLIF(current_setting('role'), 'none'),
        session_user::TEXT
    )::NAME;

    IF NOT pg_has_role(v_role, 'app_writer', 'MEMBER') THEN
        RAISE EXCEPTION 'Операция недоступна для данной роли';
    END IF;

    IF operation_name IS DISTINCT FROM 'delete_medicine' THEN
        RAISE EXCEPTION 'Запрещенная операция';
    END IF;

    IF duration_min IS NULL
       OR duration_min < 1
       OR duration_min > 15 THEN
        RAISE EXCEPTION 'Допустимый срок доступа: 1-15 минут';
    END IF;

    v_now := clock_timestamp();
    v_expires := v_now + make_interval(mins => duration_min);
    v_ticket := gen_random_uuid()::TEXT;

    INSERT INTO audit.temp_access_log (
        request_time, caller_role, login_role,
        operation, expires_at, backend_pid, ticket_hash
    )
    VALUES (
        v_now, v_role, session_user,
        operation_name, v_expires, pg_backend_pid(),
        sha256(convert_to(v_ticket, 'UTF8'))
    );

    PERFORM set_config(
        'app.temp_privilege_until', v_expires::TEXT, false
    );

    PERFORM set_config(
        'app.temp_privilege_ticket', v_ticket, false
    );

    RETURN v_expires;
END;
$$;


ALTER FUNCTION app.request_temp_privilege(operation_name text, duration_min integer) OWNER TO security_admin;

--
-- TOC entry 5184 (class 0 OID 0)
-- Dependencies: 286
-- Name: FUNCTION request_temp_privilege(operation_name text, duration_min integer); Type: COMMENT; Schema: app; Owner: security_admin
--

COMMENT ON FUNCTION app.request_temp_privilege(operation_name text, duration_min integer) IS 'Предоставление временного доступа на удаление препарата';

--
-- TOC entry 265 (class 1259 OID 57630)
-- Name: temp_access_log; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.temp_access_log (
    request_id bigint NOT NULL,
    request_time timestamp with time zone NOT NULL,
    caller_role name NOT NULL,
    login_role name NOT NULL,
    operation text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    backend_pid integer NOT NULL,
    ticket_hash bytea NOT NULL,
    CONSTRAINT temp_access_log_check CHECK ((expires_at > request_time))
);


ALTER TABLE audit.temp_access_log OWNER TO postgres;

--
-- TOC entry 5235 (class 0 OID 0)
-- Dependencies: 265
-- Name: TABLE temp_access_log; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON TABLE audit.temp_access_log IS 'Журнал запросов временных привилегий JIT';

--
-- TOC entry 264 (class 1259 OID 57629)
-- Name: temp_access_log_request_id_seq; Type: SEQUENCE; Schema: audit; Owner: postgres
--

ALTER TABLE audit.temp_access_log ALTER COLUMN request_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME audit.temp_access_log_request_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

--
-- TOC entry 4938 (class 2606 OID 57637)
-- Name: temp_access_log temp_access_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.temp_access_log
    ADD CONSTRAINT temp_access_log_pkey PRIMARY KEY (request_id);

--
-- TOC entry 4936 (class 1259 OID 57642)
-- Name: idx_temp_access_ticket; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_temp_access_ticket ON audit.temp_access_log USING btree (ticket_hash);

--
-- TOC entry 4953 (class 2620 OID 57641)
-- Name: medicine jit_medicine_delete_row; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER jit_medicine_delete_row BEFORE DELETE ON app.medicine FOR EACH ROW EXECUTE FUNCTION app.check_temp_privilege();

--
-- TOC entry 4954 (class 2620 OID 57640)
-- Name: medicine jit_medicine_delete_statement; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER jit_medicine_delete_statement BEFORE DELETE ON app.medicine FOR EACH STATEMENT EXECUTE FUNCTION app.check_temp_privilege();

--
-- TOC entry 5181 (class 0 OID 0)
-- Dependencies: 287
-- Name: FUNCTION check_temp_privilege(); Type: ACL; Schema: app; Owner: security_admin
--

REVOKE ALL ON FUNCTION app.check_temp_privilege() FROM PUBLIC;

--
-- TOC entry 5185 (class 0 OID 0)
-- Dependencies: 286
-- Name: FUNCTION request_temp_privilege(operation_name text, duration_min integer); Type: ACL; Schema: app; Owner: security_admin
--

REVOKE ALL ON FUNCTION app.request_temp_privilege(operation_name text, duration_min integer) FROM PUBLIC;
GRANT ALL ON FUNCTION app.request_temp_privilege(operation_name text, duration_min integer) TO app_writer;

--
-- TOC entry 5236 (class 0 OID 0)
-- Dependencies: 265
-- Name: TABLE temp_access_log; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT,INSERT ON TABLE audit.temp_access_log TO security_admin;
GRANT SELECT ON TABLE audit.temp_access_log TO auditor;

-- Дополнения итоговой версии проекта по данной теме.
GRANT EXECUTE ON FUNCTION app.request_temp_privilege(text,integer) TO app_writer;

-- Проверки (фрагменты tests.sql; запускать отдельно после init.sql).
-- Заранее проверьте, что используется только учебная база.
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
