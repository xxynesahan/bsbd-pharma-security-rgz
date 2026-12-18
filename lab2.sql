-- ЛР2 — SECURITY DEFINER, журнал вызовов, CHECK и триггер
-- Проект: защита БД фармацевтических компаний, PostgreSQL 17.
-- Тематическая выборка из итогового init.sql и tests.sql для приложения к отчёту.
-- НЕ отдельная миграция: объекты зависят друг от друга и уже входят в init.sql.
-- Для развёртывания используйте init.sql на новой учебной БД.
-- Полная загрузка обезличенных тестовых данных находится в init.sql;
-- здесь приведены определения объектов, права и отдельные примеры проверок.

--
-- TOC entry 283 (class 1255 OID 24906)
-- Name: check_medicine_status(); Type: FUNCTION; Schema: app; Owner: postgres
--

CREATE FUNCTION app.check_medicine_status() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF (NEW.status = 'В НАЛИЧИИ' AND NEW.kol <= 0) THEN
        RAISE EXCEPTION 'При статусе "В наличии" количество должно быть больше 0';
    ELSIF (NEW.status = 'ЗАКОНЧИЛСЯ' AND NEW.kol != 0) THEN
        RAISE EXCEPTION 'При статусе "Закончился" количество должно быть 0';
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION app.check_medicine_status() OWNER TO postgres;

--
-- TOC entry 281 (class 1255 OID 24871)
-- Name: create_medicine(integer, integer, character varying, integer, character varying); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'app', 'ref', 'audit'
    AS $$
DECLARE
    created_medicine_id INTEGER;
    is_partner_exists BOOLEAN;
    is_company_exists BOOLEAN;
    v_error_msg TEXT;
BEGIN
    -- Валидация названия
    IF new_name IS NULL OR trim(new_name) = '' THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'name пустой', FALSE, 'Название лекарства не может быть пустым');
        RAISE NOTICE 'Ошибка: название лекарства не может быть пустым';
        RETURN NULL;
    END IF;

    -- Валидация количества
    IF new_kol IS NULL OR new_kol < 0 THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'kol=' || new_kol, FALSE, 'Количество не может быть отрицательным');
        RAISE NOTICE 'Ошибка: количество не может быть отрицательным';
        RETURN NULL;
    END IF;

    -- Валидация статуса
    IF upper(trim(new_status)) NOT IN ('В НАЛИЧИИ', 'ЗАКОНЧИЛСЯ') THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'status=[provided]', FALSE, 'Неверный статус');
        RAISE NOTICE 'Ошибка: статус должен быть "В наличии" или "Закончился"';
        RETURN NULL;
    END IF;

    -- Проверка соответствия статуса и количества
    IF upper(trim(new_status)) = 'В НАЛИЧИИ' AND new_kol <= 0 THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'kol=' || new_kol || ', status=[provided]', FALSE, 'Несоответствие статуса и количества');
        RAISE NOTICE 'Ошибка: при статусе "В наличии" количество должно быть больше 0';
        RETURN NULL;
    END IF;

    IF upper(trim(new_status)) = 'ЗАКОНЧИЛСЯ' AND new_kol != 0 THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'kol=' || new_kol || ', status=[provided]', FALSE, 'Несоответствие статуса и количества');
        RAISE NOTICE 'Ошибка: при статусе "Закончился" количество должно быть 0';
        RETURN NULL;
    END IF;

    -- Проверка партнера
    SELECT EXISTS(SELECT 1 FROM app.partners WHERE partners_id = new_partners_id) INTO is_partner_exists;
    IF NOT is_partner_exists THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'partners_id=' || new_partners_id, FALSE, 'Партнер не найден');
        RAISE NOTICE 'Ошибка: партнер с ID % не существует', new_partners_id;
        RETURN NULL;
    END IF;

    -- Проверка компании (исправлена опечатка companie -> company)
    SELECT EXISTS(SELECT 1 FROM app.companies WHERE company_id = new_company_id) INTO is_company_exists;
    IF NOT is_company_exists THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'company_id=' || new_company_id, FALSE, 'Компания не найдена');
        RAISE NOTICE 'Ошибка: компания с ID % не существует', new_company_id;
        RETURN NULL;
    END IF;

    -- Вставка записи
    INSERT INTO app.medicine (partners_id, company_id, name, kol, date, status)
    VALUES (new_partners_id, new_company_id, trim(new_name), new_kol, CURRENT_DATE, trim(new_status))
    RETURNING medicine_id INTO created_medicine_id;

    -- Логирование успеха
    INSERT INTO audit.function_calls (function_name, caller_role, input_params, success)
    VALUES ('app.create_medicine', session_user, 'name=[provided]', TRUE);

    RETURN created_medicine_id;

EXCEPTION
    WHEN unique_violation THEN
        v_error_msg := 'Лекарство с таким названием уже существует';
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'name=[provided]', FALSE, v_error_msg);
        RAISE NOTICE 'Ошибка: %', v_error_msg;
        RETURN NULL;
    WHEN OTHERS THEN
        v_error_msg := 'Ошибка выполнения операции';
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.create_medicine', session_user, 'name=[provided]', FALSE, v_error_msg);
        RAISE NOTICE 'Ошибка: %', v_error_msg;
        RETURN NULL;
END;
$$;


ALTER FUNCTION app.create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying) OWNER TO app_owner;

--
-- TOC entry 5182 (class 0 OID 0)
-- Dependencies: 281
-- Name: FUNCTION create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying); Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON FUNCTION app.create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying) IS 'Безопасное создание лекарства с валидацией и логированием';

--
-- TOC entry 282 (class 1255 OID 24872)
-- Name: update_license_date(integer, date); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.update_license_date(input_licenses_id integer, input_new_end_date date) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'app', 'ref', 'audit'
    AS $$
DECLARE
    is_license_exists BOOLEAN;
    current_end_date_value DATE;
    v_error_msg TEXT;
BEGIN
    -- Проверка существования лицензии
    SELECT EXISTS(SELECT 1 FROM app.licensee WHERE licenses_id = input_licenses_id) INTO is_license_exists;
    IF NOT is_license_exists THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.update_license_date', session_user, 'licenses_id=' || input_licenses_id, FALSE, 'Лицензия не найдена');
        RAISE NOTICE 'Ошибка: лицензии с ID % нет', input_licenses_id;
        RETURN FALSE;
    END IF;

    -- Проверка, что дата в будущем
    IF input_new_end_date <= CURRENT_DATE THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.update_license_date', session_user, 'new_date=' || input_new_end_date, FALSE, 'Дата не в будущем');
        RAISE NOTICE 'Ошибка: новая дата должна быть в будущем';
        RETURN FALSE;
    END IF;

    -- Проверка, что новая дата больше текущей
    SELECT end_date INTO current_end_date_value FROM app.licensee WHERE licenses_id = input_licenses_id;
    IF input_new_end_date <= current_end_date_value THEN
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.update_license_date', session_user, 'new_date=' || input_new_end_date || ', current_date=' || current_end_date_value, FALSE, 'Дата не больше текущей');
        RAISE NOTICE 'Ошибка: новая дата окончания должна быть больше текущей (%)', current_end_date_value;
        RETURN FALSE;
    END IF;

    -- Обновление
    UPDATE app.licensee
    SET end_date = input_new_end_date
    WHERE licenses_id = input_licenses_id;

    -- Логирование успеха
    INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
    VALUES ('app.update_license_date', session_user, 'licenses_id=' || input_licenses_id, TRUE, 'Успешно. Старая дата: ' || current_end_date_value);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        v_error_msg := 'Ошибка выполнения операции';
        INSERT INTO audit.function_calls (function_name, caller_role, input_params, success, error_message)
        VALUES ('app.update_license_date', session_user, 'licenses_id=' || input_licenses_id, FALSE, v_error_msg);
        RAISE NOTICE 'Ошибка при обновлении: %', v_error_msg;
        RETURN FALSE;
END;
$$;


ALTER FUNCTION app.update_license_date(input_licenses_id integer, input_new_end_date date) OWNER TO app_owner;

--
-- TOC entry 5186 (class 0 OID 0)
-- Dependencies: 282
-- Name: FUNCTION update_license_date(input_licenses_id integer, input_new_end_date date); Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON FUNCTION app.update_license_date(input_licenses_id integer, input_new_end_date date) IS 'Безопасное обновление даты лицензии с валидацией и логированием';

--
-- TOC entry 244 (class 1259 OID 24892)
-- Name: check_test; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.check_test (
    test_id integer NOT NULL,
    status character varying(50) NOT NULL,
    kol integer NOT NULL,
    CONSTRAINT check_test_check CHECK (((((status)::text = 'В НАЛИЧИИ'::text) AND (kol > 0)) OR (((status)::text = 'ЗАКОНЧИЛСЯ'::text) AND (kol = 0))))
);


ALTER TABLE app.check_test OWNER TO postgres;

--
-- TOC entry 243 (class 1259 OID 24891)
-- Name: check_test_test_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.check_test_test_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.check_test_test_id_seq OWNER TO postgres;

--
-- TOC entry 5190 (class 0 OID 0)
-- Dependencies: 243
-- Name: check_test_test_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.check_test_test_id_seq OWNED BY app.check_test.test_id;

--
-- TOC entry 246 (class 1259 OID 24900)
-- Name: trigger_test; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.trigger_test (
    test_id integer NOT NULL,
    status character varying(50) NOT NULL,
    kol integer NOT NULL
);


ALTER TABLE app.trigger_test OWNER TO postgres;

--
-- TOC entry 245 (class 1259 OID 24899)
-- Name: trigger_test_test_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.trigger_test_test_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.trigger_test_test_id_seq OWNER TO postgres;

--
-- TOC entry 5221 (class 0 OID 0)
-- Dependencies: 245
-- Name: trigger_test_test_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.trigger_test_test_id_seq OWNED BY app.trigger_test.test_id;

--
-- TOC entry 242 (class 1259 OID 24862)
-- Name: function_calls; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.function_calls (
    call_id bigint NOT NULL,
    call_time timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    function_name character varying(100) NOT NULL,
    caller_role character varying(100) NOT NULL,
    input_params text,
    success boolean NOT NULL,
    error_message text
);


ALTER TABLE audit.function_calls OWNER TO postgres;

--
-- TOC entry 5225 (class 0 OID 0)
-- Dependencies: 242
-- Name: TABLE function_calls; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON TABLE audit.function_calls IS 'Журнал вызовов SECURITY DEFINER-функций';

--
-- TOC entry 241 (class 1259 OID 24861)
-- Name: function_calls_call_id_seq; Type: SEQUENCE; Schema: audit; Owner: postgres
--

CREATE SEQUENCE audit.function_calls_call_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE audit.function_calls_call_id_seq OWNER TO postgres;

--
-- TOC entry 5227 (class 0 OID 0)
-- Dependencies: 241
-- Name: function_calls_call_id_seq; Type: SEQUENCE OWNED BY; Schema: audit; Owner: postgres
--

ALTER SEQUENCE audit.function_calls_call_id_seq OWNED BY audit.function_calls.call_id;

--
-- TOC entry 4835 (class 2604 OID 24895)
-- Name: check_test test_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.check_test ALTER COLUMN test_id SET DEFAULT nextval('app.check_test_test_id_seq'::regclass);

--
-- TOC entry 4836 (class 2604 OID 24903)
-- Name: trigger_test test_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.trigger_test ALTER COLUMN test_id SET DEFAULT nextval('app.trigger_test_test_id_seq'::regclass);

--
-- TOC entry 4833 (class 2604 OID 24865)
-- Name: function_calls call_id; Type: DEFAULT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.function_calls ALTER COLUMN call_id SET DEFAULT nextval('audit.function_calls_call_id_seq'::regclass);

--
-- TOC entry 4903 (class 2606 OID 24898)
-- Name: check_test check_test_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.check_test
    ADD CONSTRAINT check_test_pkey PRIMARY KEY (test_id);

--
-- TOC entry 4905 (class 2606 OID 24905)
-- Name: trigger_test trigger_test_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.trigger_test
    ADD CONSTRAINT trigger_test_pkey PRIMARY KEY (test_id);

--
-- TOC entry 4901 (class 2606 OID 24870)
-- Name: function_calls function_calls_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.function_calls
    ADD CONSTRAINT function_calls_pkey PRIMARY KEY (call_id);

--
-- TOC entry 4956 (class 2620 OID 24907)
-- Name: trigger_test trg_check_medicine_status; Type: TRIGGER; Schema: app; Owner: postgres
--

CREATE TRIGGER trg_check_medicine_status BEFORE INSERT OR UPDATE ON app.trigger_test FOR EACH ROW EXECUTE FUNCTION app.check_medicine_status();

--
-- TOC entry 5183 (class 0 OID 0)
-- Dependencies: 281
-- Name: FUNCTION create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying) FROM PUBLIC;
GRANT ALL ON FUNCTION app.create_medicine(new_partners_id integer, new_company_id integer, new_name character varying, new_kol integer, new_status character varying) TO app_writer;

--
-- TOC entry 5187 (class 0 OID 0)
-- Dependencies: 282
-- Name: FUNCTION update_license_date(input_licenses_id integer, input_new_end_date date); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.update_license_date(input_licenses_id integer, input_new_end_date date) FROM PUBLIC;
GRANT ALL ON FUNCTION app.update_license_date(input_licenses_id integer, input_new_end_date date) TO app_writer;

--
-- TOC entry 5189 (class 0 OID 0)
-- Dependencies: 244
-- Name: TABLE check_test; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.check_test TO auditor;

--
-- TOC entry 5191 (class 0 OID 0)
-- Dependencies: 243
-- Name: SEQUENCE check_test_test_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.check_test_test_id_seq TO app_owner;

--
-- TOC entry 5220 (class 0 OID 0)
-- Dependencies: 246
-- Name: TABLE trigger_test; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.trigger_test TO auditor;

--
-- TOC entry 5222 (class 0 OID 0)
-- Dependencies: 245
-- Name: SEQUENCE trigger_test_test_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.trigger_test_test_id_seq TO app_owner;

--
-- TOC entry 5226 (class 0 OID 0)
-- Dependencies: 242
-- Name: TABLE function_calls; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT,INSERT ON TABLE audit.function_calls TO app_owner;
GRANT SELECT ON TABLE audit.function_calls TO auditor;

--
-- TOC entry 5228 (class 0 OID 0)
-- Dependencies: 241
-- Name: SEQUENCE function_calls_call_id_seq; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT,USAGE ON SEQUENCE audit.function_calls_call_id_seq TO app_owner;

-- Дополнения итоговой версии проекта по данной теме.
ALTER FUNCTION app.create_medicine(integer,integer,character varying,integer,character varying) SET search_path=pg_catalog,app,ref,audit,pg_temp;
ALTER FUNCTION app.update_license_date(integer,date) SET search_path=pg_catalog,app,ref,audit,pg_temp;
-- Владелец app_owner не суперпользователь; FORCE RLS остается включен.
-- Сравнение на одинаковом правиле: недопустимый статус также запрещен.
CREATE OR REPLACE FUNCTION app.check_medicine_status() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF NOT ((NEW.status='В НАЛИЧИИ' AND NEW.kol>0) OR
         (NEW.status='ЗАКОНЧИЛСЯ' AND NEW.kol=0)) THEN
     RAISE EXCEPTION 'Несогласованные статус и количество' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;

GRANT EXECUTE ON FUNCTION app.create_medicine(integer,integer,character varying,integer,character varying),app.update_license_date(integer,date) TO app_writer;

-- Проверки (фрагменты tests.sql; запускать отдельно после init.sql).
-- Заранее проверьте, что используется только учебная база.
-- Сравнение CHECK/триггера (EXPLAIN ANALYZE исполняет INSERT).
BEGIN;
EXPLAIN (ANALYZE,BUFFERS) INSERT INTO app.check_test(status,kol)
SELECT 'В НАЛИЧИИ',i FROM generate_series(1,10000) AS g(i);
ROLLBACK;
BEGIN;
EXPLAIN (ANALYZE,BUFFERS) INSERT INTO app.trigger_test(status,kol)
SELECT 'В НАЛИЧИИ',i FROM generate_series(1,10000) AS g(i);
ROLLBACK;

-- Позитивная проверка бизнес-функций под ролью своей сети; откат.
BEGIN;
SET LOCAL ROLE network_1_writer;
SELECT app.create_medicine(1,1,'JIT_FUNC_TEST',1,'В наличии');
SELECT app.update_license_date(licenses_id, GREATEST(end_date,CURRENT_DATE)+365)
FROM app.licensee ORDER BY licenses_id LIMIT 1;
ROLLBACK;

-- Дополнительные сценарии по ЛР2 (на учебной БД, отдельно).
-- Отрицательные тесты должны выдавать ошибку, а не изменять данные.
BEGIN;
SET LOCAL ROLE network_1_reader;
SELECT company_id, name FROM app.companies;
ROLLBACK;

BEGIN;
SET LOCAL ROLE network_1_writer;
CREATE TABLE app.lab2_ddl_test(id integer); -- ожидается отказ
ROLLBACK;

BEGIN;
SET LOCAL ROLE network_1_writer;
SELECT app.create_medicine(1,1,'LAB2_TEST',-1,'В наличии'); -- ошибка валидации
ROLLBACK;

BEGIN;
SET LOCAL ROLE network_1_reader;
SELECT app.create_medicine(1,1,'LAB2_TEST',1,'В наличии'); -- отказ EXECUTE
ROLLBACK;

BEGIN;
SET LOCAL ROLE network_1_writer;
INSERT INTO audit.function_calls(function_name,caller_role,input_params,success)
VALUES ('test',current_user,'{}',true); -- отказ прямой записи
ROLLBACK;

SELECT call_time,function_name,caller_role,success,error_message
FROM audit.function_calls ORDER BY call_id DESC;
