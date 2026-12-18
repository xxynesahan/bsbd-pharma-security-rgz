-- ЛР4 — Безопасные представления, аудит, производительность и архивирование
-- Проект: защита БД фармацевтических компаний, PostgreSQL 17.
-- Тематическая выборка из итогового init.sql и tests.sql для приложения к отчёту.
-- НЕ отдельная миграция: объекты зависят друг от друга и уже входят в init.sql.
-- Для развёртывания используйте init.sql на новой учебной БД.
-- Полная загрузка обезличенных тестовых данных находится в init.sql;
-- здесь приведены определения объектов, права и отдельные примеры проверок.

--
-- TOC entry 280 (class 1255 OID 49479)
-- Name: backup_audit_logs(integer); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.backup_audit_logs(days_interval integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    moved_count INTEGER;
BEGIN
    IF days_interval IS NULL OR days_interval < 0 THEN
        RAISE EXCEPTION 'Некорректное количество дней';
    END IF;

    WITH moved AS (
        DELETE FROM audit.row_change_log
        WHERE changed_at < CURRENT_TIMESTAMP
            - make_interval(days => days_interval)
        RETURNING *
    )
    INSERT INTO audit.row_change_log_archive
    SELECT moved.*, CURRENT_TIMESTAMP
    FROM moved;

    GET DIAGNOSTICS moved_count = ROW_COUNT;

    RETURN moved_count;
END;
$$;


ALTER FUNCTION audit.backup_audit_logs(days_interval integer) OWNER TO postgres;

--
-- TOC entry 267 (class 1255 OID 49459)
-- Name: log_row_changes(); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.log_row_changes() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'audit'
    AS $$
DECLARE
    old_json JSONB;
    new_json JSONB;
    full_table_name TEXT;
    net_id INTEGER;
BEGIN
    full_table_name := TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME;

    old_json := audit.mask_sensitive_data(
        to_jsonb(OLD), full_table_name
    );

    IF TG_OP = 'UPDATE' THEN
        new_json := audit.mask_sensitive_data(
            to_jsonb(NEW), full_table_name
        );
    END IF;

    IF TG_TABLE_NAME = 'medicine' THEN
        SELECT network_id INTO net_id
        FROM app.companies
        WHERE company_id = OLD.company_id;
    END IF;

    INSERT INTO audit.row_change_log (
        table_name, operation, old_data,
        new_data, changed_by, network_id
    )
    VALUES (
        full_table_name, LEFT(TG_OP, 1),
        old_json, new_json, session_user, net_id
    );

    RETURN NULL;
END;
$$;


ALTER FUNCTION audit.log_row_changes() OWNER TO postgres;

--
-- TOC entry 268 (class 1255 OID 49463)
-- Name: mask_sensitive_data(jsonb, text); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.mask_sensitive_data(data jsonb, table_name text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
    masked_data JSONB := data;
    field TEXT;
BEGIN
    IF table_name = 'app.patient' THEN
        FOREACH field IN ARRAY ARRAY[
            'first_name', 'last_name',
            'middle_name', 'phone',
            'date_of_birth', 'medical_history'
        ]
        LOOP
            IF masked_data ? field THEN
                masked_data := jsonb_set(
                    masked_data, ARRAY[field], '"***"'
                );
            END IF;
        END LOOP;

    ELSIF table_name = 'app.recipe' THEN
        FOREACH field IN ARRAY ARRAY[
            'diagnosis', 'medicine'
        ]
        LOOP
            IF masked_data ? field THEN
                masked_data := jsonb_set(
                    masked_data, ARRAY[field], '"***"'
                );
            END IF;
        END LOOP;
    END IF;

    RETURN masked_data;
END;
$$;


ALTER FUNCTION audit.mask_sensitive_data(data jsonb, table_name text) OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 259 (class 1259 OID 49437)
-- Name: companies_public; Type: VIEW; Schema: app; Owner: postgres
--

CREATE VIEW app.companies_public WITH (security_invoker='true') AS
 SELECT company_id,
    name,
    address,
    phone,
    website,
    network_id
   FROM app.companies
  WHERE (network_id = app.get_user_network_id())
  WITH CASCADED CHECK OPTION;


ALTER VIEW app.companies_public OWNER TO postgres;

--
-- TOC entry 260 (class 1259 OID 49441)
-- Name: medicine_reports; Type: VIEW; Schema: app; Owner: postgres
--

CREATE VIEW app.medicine_reports WITH (security_barrier='true', security_invoker='true') AS
 SELECT c.network_id,
    m.status,
    count(*) AS total_medicines,
    sum(m.kol) AS total_quantity
   FROM (app.medicine m
     JOIN app.companies c ON ((m.company_id = c.company_id)))
  WHERE (c.network_id = app.get_user_network_id())
  GROUP BY c.network_id, m.status;


ALTER VIEW app.medicine_reports OWNER TO postgres;

--
-- TOC entry 262 (class 1259 OID 49446)
-- Name: row_change_log; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.row_change_log (
    log_id integer NOT NULL,
    table_name text NOT NULL,
    operation character(1) NOT NULL,
    old_data jsonb,
    new_data jsonb,
    changed_by text NOT NULL,
    changed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    network_id integer
);


ALTER TABLE audit.row_change_log OWNER TO postgres;

--
-- TOC entry 261 (class 1259 OID 49445)
-- Name: row_change_log_log_id_seq; Type: SEQUENCE; Schema: audit; Owner: postgres
--

CREATE SEQUENCE audit.row_change_log_log_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE audit.row_change_log_log_id_seq OWNER TO postgres;

--
-- TOC entry 5233 (class 0 OID 0)
-- Dependencies: 261
-- Name: row_change_log_log_id_seq; Type: SEQUENCE OWNED BY; Schema: audit; Owner: postgres
--

ALTER SEQUENCE audit.row_change_log_log_id_seq OWNED BY audit.row_change_log.log_id;

--
-- TOC entry 263 (class 1259 OID 49465)
-- Name: row_change_log_archive; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.row_change_log_archive (
    log_id integer DEFAULT nextval('audit.row_change_log_log_id_seq'::regclass) NOT NULL,
    table_name text NOT NULL,
    operation character(1) NOT NULL,
    old_data jsonb,
    new_data jsonb,
    changed_by text NOT NULL,
    changed_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    network_id integer,
    archived_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP
);


ALTER TABLE audit.row_change_log_archive OWNER TO postgres;

--
-- TOC entry 4847 (class 2604 OID 49449)
-- Name: row_change_log log_id; Type: DEFAULT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log ALTER COLUMN log_id SET DEFAULT nextval('audit.row_change_log_log_id_seq'::regclass);

--
-- TOC entry 4934 (class 2606 OID 49473)
-- Name: row_change_log_archive row_change_log_archive_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log_archive
    ADD CONSTRAINT row_change_log_archive_pkey PRIMARY KEY (log_id);

--
-- TOC entry 4929 (class 2606 OID 49454)
-- Name: row_change_log row_change_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log
    ADD CONSTRAINT row_change_log_pkey PRIMARY KEY (log_id);

--
-- TOC entry 4884 (class 1259 OID 49464)
-- Name: idx_medicine_company_status; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_medicine_company_status ON app.medicine USING btree (company_id, status);

--
-- TOC entry 4924 (class 1259 OID 49457)
-- Name: idx_row_change_log_network; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_network ON audit.row_change_log USING btree (network_id);

--
-- TOC entry 4925 (class 1259 OID 49456)
-- Name: idx_row_change_log_operation; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_operation ON audit.row_change_log USING btree (operation);

--
-- TOC entry 4926 (class 1259 OID 49455)
-- Name: idx_row_change_log_table; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_table ON audit.row_change_log USING btree (table_name);

--
-- TOC entry 4927 (class 1259 OID 49458)
-- Name: idx_row_change_log_time; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_time ON audit.row_change_log USING btree (changed_at);

--
-- TOC entry 4930 (class 1259 OID 49477)
-- Name: row_change_log_archive_changed_at_idx; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX row_change_log_archive_changed_at_idx ON audit.row_change_log_archive USING btree (changed_at);

--
-- TOC entry 4931 (class 1259 OID 49476)
-- Name: row_change_log_archive_network_id_idx; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX row_change_log_archive_network_id_idx ON audit.row_change_log_archive USING btree (network_id);

--
-- TOC entry 4932 (class 1259 OID 49475)
-- Name: row_change_log_archive_operation_idx; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX row_change_log_archive_operation_idx ON audit.row_change_log_archive USING btree (operation);

--
-- TOC entry 4935 (class 1259 OID 49474)
-- Name: row_change_log_archive_table_name_idx; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX row_change_log_archive_table_name_idx ON audit.row_change_log_archive USING btree (table_name);

--
-- TOC entry 4955 (class 2620 OID 49462)
-- Name: medicine medicine_audit_trigger; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER medicine_audit_trigger AFTER DELETE OR UPDATE ON app.medicine FOR EACH ROW EXECUTE FUNCTION audit.log_row_changes();

--
-- TOC entry 4957 (class 2620 OID 49460)
-- Name: patient patient_audit_trigger; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER patient_audit_trigger AFTER DELETE OR UPDATE ON app.patient FOR EACH ROW EXECUTE FUNCTION audit.log_row_changes();

--
-- TOC entry 4958 (class 2620 OID 49461)
-- Name: recipe recipe_audit_trigger; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER recipe_audit_trigger AFTER DELETE OR UPDATE ON app.recipe FOR EACH ROW EXECUTE FUNCTION audit.log_row_changes();

--
-- TOC entry 5188 (class 0 OID 0)
-- Dependencies: 280
-- Name: FUNCTION backup_audit_logs(days_interval integer); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.backup_audit_logs(days_interval integer) FROM PUBLIC;

--
-- TOC entry 5198 (class 0 OID 0)
-- Dependencies: 259
-- Name: TABLE companies_public; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.companies_public TO app_reader;
GRANT SELECT,INSERT,UPDATE ON TABLE app.companies_public TO app_writer;

--
-- TOC entry 5209 (class 0 OID 0)
-- Dependencies: 260
-- Name: TABLE medicine_reports; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.medicine_reports TO app_reader;
GRANT SELECT ON TABLE app.medicine_reports TO app_writer;

--
-- TOC entry 5232 (class 0 OID 0)
-- Dependencies: 262
-- Name: TABLE row_change_log; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON TABLE audit.row_change_log TO auditor;
GRANT SELECT ON TABLE audit.row_change_log TO auditors;

--
-- TOC entry 5234 (class 0 OID 0)
-- Dependencies: 263
-- Name: TABLE row_change_log_archive; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON TABLE audit.row_change_log_archive TO auditor;
GRANT SELECT ON TABLE audit.row_change_log_archive TO auditors;

-- Дополнения итоговой версии проекта по данной теме.
GRANT INSERT ON audit.row_change_log TO security_admin;
GRANT USAGE ON SEQUENCE audit.row_change_log_log_id_seq TO security_admin;
GRANT EXECUTE ON FUNCTION audit.mask_sensitive_data(jsonb,text) TO security_admin;
ALTER FUNCTION audit.log_row_changes() OWNER TO security_admin;
ALTER FUNCTION audit.log_row_changes() SET search_path=pg_catalog,pg_temp;
ALTER FUNCTION audit.mask_sensitive_data(jsonb,text) SET search_path=pg_catalog,pg_temp;

CREATE OR REPLACE FUNCTION audit.backup_audit_logs(days_interval integer) RETURNS integer
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $$
DECLARE moved_count integer;
BEGIN
 IF days_interval IS NULL OR days_interval<0 THEN
   RAISE EXCEPTION 'Некорректное количество дней';
 END IF;
 WITH moved AS (
  DELETE FROM audit.row_change_log
  WHERE changed_at < CURRENT_TIMESTAMP - make_interval(days=>days_interval)
  RETURNING log_id,table_name,operation,old_data,new_data,changed_by,changed_at,network_id
 )
 INSERT INTO audit.row_change_log_archive(log_id,table_name,operation,old_data,new_data,changed_by,changed_at,network_id,archived_at)
 SELECT log_id,table_name,operation,old_data,new_data,changed_by,changed_at,network_id,CURRENT_TIMESTAMP FROM moved;
 GET DIAGNOSTICS moved_count=ROW_COUNT;
 RETURN moved_count;
END $$;
GRANT EXECUTE ON FUNCTION audit.backup_audit_logs(integer) TO security_admin;
GRANT SELECT,DELETE ON audit.row_change_log TO security_admin;
GRANT INSERT ON audit.row_change_log_archive TO security_admin;

COMMENT ON VIEW app.companies_public IS 'Обновляемое представление компаний своего сегмента';
COMMENT ON VIEW app.medicine_reports IS 'Агрегаты лекарственных препаратов по сегментам и статусам';

-- Проверки (фрагменты tests.sql; запускать отдельно после init.sql).
-- Заранее проверьте, что используется только учебная база.
SET ROLE network_1_writer;
SELECT network_id,status,total_medicines,total_quantity FROM app.medicine_reports;
RESET ROLE;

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
