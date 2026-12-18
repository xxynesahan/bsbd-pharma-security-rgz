-- ЛР3 — Сегментация аптечных сетей, RLS и контекст сеанса
-- Проект: защита БД фармацевтических компаний, PostgreSQL 17.
-- Тематическая выборка из итогового init.sql и tests.sql для приложения к отчёту.
-- НЕ отдельная миграция: объекты зависят друг от друга и уже входят в init.sql.
-- Для развёртывания используйте init.sql на новой учебной БД.
-- Полная загрузка обезличенных тестовых данных находится в init.sql;
-- здесь приведены определения объектов, права и отдельные примеры проверок.

-- FORCE RLS из определений таблиц итогового дампа.
ALTER TABLE ONLY app.companies FORCE ROW LEVEL SECURITY;
ALTER TABLE ONLY app.licensee FORCE ROW LEVEL SECURITY;
ALTER TABLE ONLY app.medicine FORCE ROW LEVEL SECURITY;
ALTER TABLE ONLY app.partners FORCE ROW LEVEL SECURITY;

--
-- TOC entry 285 (class 1255 OID 41309)
-- Name: get_user_network_id(); Type: FUNCTION; Schema: app; Owner: postgres
--

CREATE FUNCTION app.get_user_network_id() RETURNS integer
    LANGUAGE sql STABLE
    AS $_$
    SELECT CASE
        WHEN current_user::text ~
            '^network_[1-5]_(reader|writer)$'
        THEN split_part(current_user::text, '_', 2)::INTEGER
        ELSE NULL
    END;
$_$;


ALTER FUNCTION app.get_user_network_id() OWNER TO postgres;

--
-- TOC entry 284 (class 1255 OID 41330)
-- Name: set_session_ctx(integer, text); Type: FUNCTION; Schema: app; Owner: postgres
--

CREATE FUNCTION app.set_session_ctx(p_network_id integer, p_actor_id text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'public'
    AS $$
DECLARE
    user_has_access BOOLEAN;
    current_session_user TEXT; 
BEGIN
    -- Используем session_user, чтобы видеть реального пользователя, а не владельца функции
    current_session_user := session_user; 

    IF current_session_user IN ('auditor', 'auditors') THEN
        user_has_access := true;
    ELSIF current_session_user IN ('app_owner', 'ddl_admin', 'postgres') THEN
        user_has_access := true;
    ELSIF current_session_user LIKE 'network_%' THEN
        -- Здесь правильный END вместо END CASE
        user_has_access := (
            CASE
                WHEN current_session_user LIKE 'network_1_%' AND p_network_id = 1 THEN true
                WHEN current_session_user LIKE 'network_2_%' AND p_network_id = 2 THEN true
                WHEN current_session_user LIKE 'network_3_%' AND p_network_id = 3 THEN true
                WHEN current_session_user LIKE 'network_4_%' AND p_network_id = 4 THEN true
                WHEN current_session_user LIKE 'network_5_%' AND p_network_id = 5 THEN true
                ELSE false
            END
        );
    ELSE
        user_has_access := false;
    END IF;

    -- Если доступ запрещен
    IF NOT user_has_access THEN
        RAISE EXCEPTION 'Пользователь % не имеет доступа к сети %.', current_session_user, p_network_id;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM ref.pharmacy_network WHERE network_id = p_network_id) THEN
        RAISE EXCEPTION 'Сеть с ID % не существует', p_network_id;
    END IF;

    -- Установка GUC (true = SET LOCAL, действует только в текущей транзакции)
    PERFORM set_config('app.network_id', p_network_id::TEXT, true);

    IF p_actor_id IS NOT NULL THEN
        PERFORM set_config('app.actor_id', p_actor_id, true);
    ELSE
        PERFORM set_config('app.actor_id', current_session_user, true);
    END IF;

    -- Логирование успешного вызова
    INSERT INTO audit.function_calls (
        function_name, caller_role, input_params, success, error_message
    ) VALUES (
        'set_session_ctx',
        current_session_user,
        jsonb_build_object('network_id', p_network_id, 'actor_id', COALESCE(p_actor_id, current_session_user)),
        true,
        'Контекст сессии установлен'
    );

    RAISE NOTICE 'Контекст установлен: network_id=%, actor_id=%', p_network_id, COALESCE(p_actor_id, current_session_user);

EXCEPTION
    WHEN OTHERS THEN
        -- Логирование ошибки
        INSERT INTO audit.function_calls (
            function_name, caller_role, input_params, success, error_message
        ) VALUES (
            'set_session_ctx',
            current_session_user,
            jsonb_build_object('network_id', p_network_id, 'actor_id', COALESCE(p_actor_id, current_session_user)),
            false,
            SQLERRM
        );
        RAISE;
END;
$$;


ALTER FUNCTION app.set_session_ctx(p_network_id integer, p_actor_id text) OWNER TO postgres;

--
-- TOC entry 258 (class 1259 OID 41246)
-- Name: pharmacy_network; Type: TABLE; Schema: ref; Owner: postgres
--

CREATE TABLE ref.pharmacy_network (
    network_id integer NOT NULL,
    name character varying(100) NOT NULL,
    description text,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    is_active boolean DEFAULT true
);


ALTER TABLE ref.pharmacy_network OWNER TO postgres;

--
-- TOC entry 257 (class 1259 OID 41245)
-- Name: pharmacy_network_network_id_seq; Type: SEQUENCE; Schema: ref; Owner: postgres
--

CREATE SEQUENCE ref.pharmacy_network_network_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE ref.pharmacy_network_network_id_seq OWNER TO postgres;

--
-- TOC entry 5240 (class 0 OID 0)
-- Dependencies: 257
-- Name: pharmacy_network_network_id_seq; Type: SEQUENCE OWNED BY; Schema: ref; Owner: postgres
--

ALTER SEQUENCE ref.pharmacy_network_network_id_seq OWNED BY ref.pharmacy_network.network_id;

--
-- TOC entry 4844 (class 2604 OID 41249)
-- Name: pharmacy_network network_id; Type: DEFAULT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.pharmacy_network ALTER COLUMN network_id SET DEFAULT nextval('ref.pharmacy_network_network_id_seq'::regclass);

--
-- TOC entry 4921 (class 2606 OID 41257)
-- Name: pharmacy_network pharmacy_network_name_key; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.pharmacy_network
    ADD CONSTRAINT pharmacy_network_name_key UNIQUE (name);

--
-- TOC entry 4923 (class 2606 OID 41255)
-- Name: pharmacy_network pharmacy_network_pkey; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.pharmacy_network
    ADD CONSTRAINT pharmacy_network_pkey PRIMARY KEY (network_id);

--
-- TOC entry 4870 (class 1259 OID 41284)
-- Name: idx_companies_network; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_companies_network ON app.companies USING btree (network_id);

--
-- TOC entry 4871 (class 1259 OID 41286)
-- Name: idx_companies_network_name; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_companies_network_name ON app.companies USING btree (network_id, name);

--
-- TOC entry 4877 (class 1259 OID 41285)
-- Name: idx_partners_network; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_partners_network ON app.partners USING btree (network_id);

--
-- TOC entry 4878 (class 1259 OID 41287)
-- Name: idx_partners_network_name; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_partners_network_name ON app.partners USING btree (network_id, name);

--
-- TOC entry 4939 (class 2606 OID 41258)
-- Name: companies companies_network_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies
    ADD CONSTRAINT companies_network_id_fkey FOREIGN KEY (network_id) REFERENCES ref.pharmacy_network(network_id);

--
-- TOC entry 4942 (class 2606 OID 41263)
-- Name: partners partners_network_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_network_id_fkey FOREIGN KEY (network_id) REFERENCES ref.pharmacy_network(network_id);

--
-- TOC entry 5106 (class 0 OID 16693)
-- Dependencies: 226
-- Name: companies; Type: ROW SECURITY; Schema: app; Owner: postgres
--

ALTER TABLE app.companies ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 5123 (class 3256 OID 41325)
-- Name: companies companies_auditor_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY companies_auditor_policy ON app.companies USING ((CURRENT_USER = ANY (ARRAY['auditor'::name, 'auditors'::name])));

--
-- TOC entry 5113 (class 3256 OID 41313)
-- Name: companies companies_delete_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY companies_delete_policy ON app.companies FOR DELETE USING ((network_id = app.get_user_network_id()));

--
-- TOC entry 5111 (class 3256 OID 41311)
-- Name: companies companies_insert_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY companies_insert_policy ON app.companies FOR INSERT WITH CHECK ((network_id = app.get_user_network_id()));

--
-- TOC entry 5110 (class 3256 OID 41310)
-- Name: companies companies_select_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY companies_select_policy ON app.companies FOR SELECT USING ((network_id = app.get_user_network_id()));

--
-- TOC entry 5112 (class 3256 OID 41312)
-- Name: companies companies_update_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY companies_update_policy ON app.companies FOR UPDATE USING ((network_id = app.get_user_network_id())) WITH CHECK ((network_id = app.get_user_network_id()));

--
-- TOC entry 5109 (class 0 OID 16829)
-- Dependencies: 234
-- Name: licensee; Type: ROW SECURITY; Schema: app; Owner: postgres
--

ALTER TABLE app.licensee ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 5126 (class 3256 OID 41328)
-- Name: licensee licensee_auditor_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY licensee_auditor_policy ON app.licensee USING ((CURRENT_USER = ANY (ARRAY['auditor'::name, 'auditors'::name])));

--
-- TOC entry 5122 (class 3256 OID 41324)
-- Name: licensee licensee_delete_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY licensee_delete_policy ON app.licensee FOR DELETE USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = licensee.companies_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5120 (class 3256 OID 41321)
-- Name: licensee licensee_insert_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY licensee_insert_policy ON app.licensee FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = licensee.companies_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5119 (class 3256 OID 41320)
-- Name: licensee licensee_select_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY licensee_select_policy ON app.licensee FOR SELECT USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = licensee.companies_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5121 (class 3256 OID 41322)
-- Name: licensee licensee_update_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY licensee_update_policy ON app.licensee FOR UPDATE USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = licensee.companies_id) AND (c.network_id = app.get_user_network_id()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = licensee.companies_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5108 (class 0 OID 16757)
-- Dependencies: 232
-- Name: medicine; Type: ROW SECURITY; Schema: app; Owner: postgres
--

ALTER TABLE app.medicine ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 5125 (class 3256 OID 41327)
-- Name: medicine medicine_auditor_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY medicine_auditor_policy ON app.medicine USING ((CURRENT_USER = ANY (ARRAY['auditor'::name, 'auditors'::name])));

--
-- TOC entry 5118 (class 3256 OID 41319)
-- Name: medicine medicine_delete_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY medicine_delete_policy ON app.medicine FOR DELETE USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = medicine.company_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5116 (class 3256 OID 41316)
-- Name: medicine medicine_insert_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY medicine_insert_policy ON app.medicine FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = medicine.company_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5115 (class 3256 OID 41315)
-- Name: medicine medicine_select_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY medicine_select_policy ON app.medicine FOR SELECT USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = medicine.company_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5117 (class 3256 OID 41317)
-- Name: medicine medicine_update_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY medicine_update_policy ON app.medicine FOR UPDATE USING ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = medicine.company_id) AND (c.network_id = app.get_user_network_id()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM app.companies c
  WHERE ((c.company_id = medicine.company_id) AND (c.network_id = app.get_user_network_id())))));

--
-- TOC entry 5107 (class 0 OID 16746)
-- Dependencies: 230
-- Name: partners; Type: ROW SECURITY; Schema: app; Owner: postgres
--

ALTER TABLE app.partners ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 5124 (class 3256 OID 41326)
-- Name: partners partners_auditor_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY partners_auditor_policy ON app.partners USING ((CURRENT_USER = ANY (ARRAY['auditor'::name, 'auditors'::name])));

--
-- TOC entry 5114 (class 3256 OID 41314)
-- Name: partners partners_delete_policy; Type: POLICY; Schema: app; Owner: postgres
--

CREATE POLICY partners_delete_policy ON app.partners FOR DELETE USING ((network_id = app.get_user_network_id()));

--
-- TOC entry 5239 (class 0 OID 0)
-- Dependencies: 258
-- Name: TABLE pharmacy_network; Type: ACL; Schema: ref; Owner: postgres
--

GRANT SELECT ON TABLE ref.pharmacy_network TO auditor;

-- Дополнения итоговой версии проекта по данной теме.
GRANT EXECUTE ON FUNCTION app.get_user_network_id() TO app_reader,app_writer,app_owner,auditor,dml_admin,security_admin;
GRANT EXECUTE ON FUNCTION app.set_session_ctx(integer,text) TO app_reader,app_writer,auditor,app_owner,security_admin;

-- Сохраняет RLS при выполнении существующих SD-функций под app_owner.
CREATE OR REPLACE FUNCTION app.get_user_network_id() RETURNS integer
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = pg_catalog,pg_temp AS $$
 SELECT CASE WHEN r ~ '^network_[1-5]_(reader|writer)$'
             THEN split_part(r,'_',2)::int ELSE NULL END
 FROM (SELECT CASE WHEN current_user='app_owner'
         THEN coalesce(nullif(current_setting('role'),'none'),session_user::text)
         ELSE current_user::text END AS r) AS role_context;
$$;
-- Контекст служебный, не источник полномочий.
CREATE OR REPLACE FUNCTION app.set_session_ctx(p_network_id integer,p_actor_id text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
DECLARE r text:=coalesce(nullif(current_setting('role'),'none'),session_user::text);
BEGIN
 IF p_network_id IS NULL OR NOT EXISTS (SELECT 1 FROM ref.pharmacy_network WHERE network_id=p_network_id)
 OR NOT (r IN ('auditor','auditors','postgres','app_owner','ddl_admin','security_admin')
         OR (r ~ '^network_[1-5]_(reader|writer)$' AND split_part(r,'_',2)=p_network_id::text))
 OR (p_actor_id IS NOT NULL AND p_actor_id<>r) THEN
   RAISE EXCEPTION 'Недопустимый контекст' USING ERRCODE='42501';
 END IF;
 PERFORM set_config('app.segment_id',p_network_id::text,false);
 PERFORM set_config('app.network_id',p_network_id::text,false);
 PERFORM set_config('app.actor_id',r,false);
 INSERT INTO audit.function_calls(function_name,caller_role,input_params,success)
 VALUES ('set_session_ctx',r,jsonb_build_object('network_id',p_network_id)::text,true);
END $$;
ALTER FUNCTION app.set_session_ctx(integer,text) OWNER TO security_admin;
GRANT SELECT ON ref.pharmacy_network TO security_admin;
GRANT INSERT ON audit.function_calls TO security_admin;
GRANT USAGE ON SEQUENCE audit.function_calls_call_id_seq TO security_admin;

GRANT SELECT(company_id,network_id) ON app.companies TO security_admin;
CREATE POLICY companies_audit_metadata_policy ON app.companies FOR SELECT TO security_admin USING(true);

COMMENT ON FUNCTION app.get_user_network_id() IS 'Сопоставление роли и сегмента, без доверия к произвольному GUC';

-- Проверки (фрагменты tests.sql; запускать отдельно после init.sql).
-- Заранее проверьте, что используется только учебная база.
-- RLS: проверка чужого сегмента и подмены GUC, ожидается 0.
SET ROLE network_1_writer;
SELECT set_config('app.segment_id','2',false);
SELECT company_id,network_id FROM app.companies WHERE network_id=2;
SELECT app.set_session_ctx(1,NULL);
SELECT company_id,network_id FROM app.companies_public;
RESET ROLE;

-- Аудитор видит все сегменты.
SET ROLE auditor;
SELECT network_id,count(*) AS companies_count FROM app.companies GROUP BY network_id ORDER BY network_id;
RESET ROLE;
