-- ЛР1 — Схемы, таблицы, ключи, базовые роли и логирование подключений
-- Проект: защита БД фармацевтических компаний, PostgreSQL 17.
-- Тематическая выборка из итогового init.sql и tests.sql для приложения к отчёту.
-- НЕ отдельная миграция: объекты зависят друг от друга и уже входят в init.sql.
-- Для развёртывания используйте init.sql на новой учебной БД.
-- Полная загрузка обезличенных тестовых данных находится в init.sql;
-- здесь приведены определения объектов, права и отдельные примеры проверок.

-- PostgreSQL 17. Запуск psql от администратора в НОВОЙ пустой базе.
-- Создание ролей без паролей. Для подключения задаются секреты отдельно.
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['app_reader','app_writer','app_owner','auditor','ddl_admin','dml_admin','security_admin']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname=r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE',r);
    END IF;
  END LOOP;
  FOREACH r IN ARRAY ARRAY['reader','writer','auditors','ddl_admins','dml_admins','security_admins','app_owners','network_1_reader','network_2_reader','network_3_reader','network_4_reader','network_5_reader','network_1_writer','network_2_writer','network_3_writer','network_4_writer','network_5_writer']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname=r) THEN
      EXECUTE format('CREATE ROLE %I LOGIN NOINHERIT NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE',r);
    END IF;
  END LOOP;
END $$;
-- Все 17 членств подтверждены запросом pg_auth_members на исходной БД.
-- Логин-роли NOINHERIT; членство явно INHERIT TRUE, SET TRUE.
-- В сетевых сеансах сохраняется имя network_N_* для применения RLS.
GRANT app_reader TO reader, network_1_reader, network_2_reader, network_3_reader, network_4_reader, network_5_reader WITH INHERIT TRUE, SET TRUE;
GRANT app_writer TO writer, network_1_writer, network_2_writer, network_3_writer, network_4_writer, network_5_writer WITH INHERIT TRUE, SET TRUE;
GRANT auditor TO auditors WITH INHERIT TRUE, SET TRUE;
GRANT ddl_admin TO ddl_admins WITH INHERIT TRUE, SET TRUE;
GRANT dml_admin TO dml_admins WITH INHERIT TRUE, SET TRUE;
GRANT security_admin TO security_admins WITH INHERIT TRUE, SET TRUE;
GRANT app_owner TO app_owners WITH INHERIT TRUE, SET TRUE;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name='pgaudit')
    AND current_setting('shared_preload_libraries') LIKE '%pgaudit%' THEN
   CREATE EXTENSION IF NOT EXISTS pgaudit WITH SCHEMA public;
 ELSE RAISE WARNING 'pgaudit: install extension and preload using postgresql.conf before init';
 END IF;
END $$;

--

--
-- TOC entry 7 (class 2615 OID 16670)
-- Name: app; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA app;


ALTER SCHEMA app OWNER TO postgres;

--
-- TOC entry 4 (class 2615 OID 16672)
-- Name: audit; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA audit;


ALTER SCHEMA audit OWNER TO postgres;

--
-- TOC entry 8 (class 2615 OID 16671)
-- Name: ref; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA ref;


ALTER SCHEMA ref OWNER TO postgres;

--
-- TOC entry 9 (class 2615 OID 16673)
-- Name: stg; Type: SCHEMA; Schema: -; Owner: postgres
--

CREATE SCHEMA stg;


ALTER SCHEMA stg OWNER TO postgres;

--
-- TOC entry 266 (class 1255 OID 16910)
-- Name: connection(text); Type: FUNCTION; Schema: audit; Owner: security_admin
--

CREATE FUNCTION audit.connection(usernames text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
BEGIN
    INSERT INTO audit.login_log (login_time, username, client_ip) VALUES (now(), usernames, COALESCE(inet_client_addr()::text, '127.0.0.1'));
END;
$$;


ALTER FUNCTION audit.connection(usernames text) OWNER TO security_admin;

--
-- TOC entry 226 (class 1259 OID 16693)
-- Name: companies; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.companies (
    company_id integer NOT NULL,
    name character varying(100) NOT NULL,
    address text NOT NULL,
    phone character varying(20) NOT NULL,
    website character varying(200) NOT NULL,
    network_id integer NOT NULL
);

ALTER TABLE ONLY app.companies FORCE ROW LEVEL SECURITY;


ALTER TABLE app.companies OWNER TO postgres;

--
-- TOC entry 225 (class 1259 OID 16692)
-- Name: companies_company_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.companies_company_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.companies_company_id_seq OWNER TO postgres;

--
-- TOC entry 5193 (class 0 OID 0)
-- Dependencies: 225
-- Name: companies_company_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.companies_company_id_seq OWNED BY app.companies.company_id;

--
-- TOC entry 228 (class 1259 OID 16704)
-- Name: companies_department; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.companies_department (
    companies_department_id integer NOT NULL,
    company_id integer NOT NULL,
    department_id integer NOT NULL,
    expenses_on_average numeric(12,2) NOT NULL,
    CONSTRAINT companies_department_expenses_on_average_check CHECK ((expenses_on_average >= (0)::numeric))
);


ALTER TABLE app.companies_department OWNER TO postgres;

--
-- TOC entry 227 (class 1259 OID 16703)
-- Name: companies_department_companies_department_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.companies_department_companies_department_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.companies_department_companies_department_id_seq OWNER TO postgres;

--
-- TOC entry 5196 (class 0 OID 0)
-- Dependencies: 227
-- Name: companies_department_companies_department_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.companies_department_companies_department_id_seq OWNED BY app.companies_department.companies_department_id;

--
-- TOC entry 256 (class 1259 OID 33114)
-- Name: dispensing_medications; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.dispensing_medications (
    dispensing_medications_id integer NOT NULL,
    workers_id integer NOT NULL,
    recipe_id integer NOT NULL,
    approved boolean DEFAULT false NOT NULL,
    date_issue date NOT NULL
);


ALTER TABLE app.dispensing_medications OWNER TO postgres;

--
-- TOC entry 255 (class 1259 OID 33113)
-- Name: dispensing_medications_dispensing_medications_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.dispensing_medications_dispensing_medications_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.dispensing_medications_dispensing_medications_id_seq OWNER TO postgres;

--
-- TOC entry 5200 (class 0 OID 0)
-- Dependencies: 255
-- Name: dispensing_medications_dispensing_medications_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.dispensing_medications_dispensing_medications_id_seq OWNED BY app.dispensing_medications.dispensing_medications_id;

--
-- TOC entry 250 (class 1259 OID 33064)
-- Name: doctor; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.doctor (
    doctor_id integer NOT NULL,
    last_name character varying(50) NOT NULL,
    first_name character varying(50) NOT NULL,
    middle_name character varying(50) NOT NULL
);


ALTER TABLE app.doctor OWNER TO postgres;

--
-- TOC entry 249 (class 1259 OID 33063)
-- Name: doctor_doctor_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.doctor_doctor_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.doctor_doctor_id_seq OWNER TO postgres;

--
-- TOC entry 5202 (class 0 OID 0)
-- Dependencies: 249
-- Name: doctor_doctor_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.doctor_doctor_id_seq OWNED BY app.doctor.doctor_id;

--
-- TOC entry 234 (class 1259 OID 16829)
-- Name: licensee; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.licensee (
    licenses_id integer NOT NULL,
    companies_id integer NOT NULL,
    data_issue date NOT NULL,
    end_date date NOT NULL,
    CONSTRAINT licensee_check CHECK ((end_date > data_issue))
);

ALTER TABLE ONLY app.licensee FORCE ROW LEVEL SECURITY;


ALTER TABLE app.licensee OWNER TO postgres;

--
-- TOC entry 233 (class 1259 OID 16828)
-- Name: licensee_licenses_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.licensee_licenses_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.licensee_licenses_id_seq OWNER TO postgres;

--
-- TOC entry 5204 (class 0 OID 0)
-- Dependencies: 233
-- Name: licensee_licenses_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.licensee_licenses_id_seq OWNED BY app.licensee.licenses_id;

--
-- TOC entry 232 (class 1259 OID 16757)
-- Name: medicine; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.medicine (
    medicine_id integer NOT NULL,
    partners_id integer NOT NULL,
    company_id integer NOT NULL,
    name character varying(100) NOT NULL,
    kol integer NOT NULL,
    date date NOT NULL,
    status character varying(50) NOT NULL,
    CONSTRAINT medicine_kol_check CHECK ((kol >= 0))
);

ALTER TABLE ONLY app.medicine FORCE ROW LEVEL SECURITY;


ALTER TABLE app.medicine OWNER TO postgres;

--
-- TOC entry 231 (class 1259 OID 16756)
-- Name: medicine_medicine_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.medicine_medicine_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.medicine_medicine_id_seq OWNER TO postgres;

--
-- TOC entry 5207 (class 0 OID 0)
-- Dependencies: 231
-- Name: medicine_medicine_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.medicine_medicine_id_seq OWNED BY app.medicine.medicine_id;

--
-- TOC entry 230 (class 1259 OID 16746)
-- Name: partners; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.partners (
    partners_id integer NOT NULL,
    name character varying(100) NOT NULL,
    address text NOT NULL,
    email character varying(100) NOT NULL,
    network_id integer NOT NULL
);

ALTER TABLE ONLY app.partners FORCE ROW LEVEL SECURITY;


ALTER TABLE app.partners OWNER TO postgres;

--
-- TOC entry 229 (class 1259 OID 16745)
-- Name: partners_partners_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.partners_partners_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.partners_partners_id_seq OWNER TO postgres;

--
-- TOC entry 5211 (class 0 OID 0)
-- Dependencies: 229
-- Name: partners_partners_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.partners_partners_id_seq OWNED BY app.partners.partners_id;

--
-- TOC entry 248 (class 1259 OID 33055)
-- Name: patient; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.patient (
    patient_id integer NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    middle_name character varying(50) NOT NULL,
    phone character varying(20) NOT NULL,
    date_of_birth date NOT NULL,
    medical_history text
);


ALTER TABLE app.patient OWNER TO postgres;

--
-- TOC entry 247 (class 1259 OID 33054)
-- Name: patient_patient_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.patient_patient_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.patient_patient_id_seq OWNER TO postgres;

--
-- TOC entry 5214 (class 0 OID 0)
-- Dependencies: 247
-- Name: patient_patient_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.patient_patient_id_seq OWNED BY app.patient.patient_id;

--
-- TOC entry 252 (class 1259 OID 33072)
-- Name: recipe; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.recipe (
    recipe_id integer NOT NULL,
    patient_id integer NOT NULL,
    doctor_id integer NOT NULL,
    diagnosis character varying(200) NOT NULL,
    date_issue date NOT NULL,
    end_date date NOT NULL,
    medicine text NOT NULL,
    CONSTRAINT recipe_check CHECK ((end_date > date_issue))
);


ALTER TABLE app.recipe OWNER TO postgres;

--
-- TOC entry 251 (class 1259 OID 33071)
-- Name: recipe_recipe_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.recipe_recipe_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.recipe_recipe_id_seq OWNER TO postgres;

--
-- TOC entry 5216 (class 0 OID 0)
-- Dependencies: 251
-- Name: recipe_recipe_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.recipe_recipe_id_seq OWNED BY app.recipe.recipe_id;

--
-- TOC entry 236 (class 1259 OID 16842)
-- Name: roszdravnadzor; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.roszdravnadzor (
    roszdravnadzor_id integer NOT NULL,
    licenses_id integer NOT NULL,
    verdict character varying(100) NOT NULL,
    date date NOT NULL
);


ALTER TABLE app.roszdravnadzor OWNER TO postgres;

--
-- TOC entry 235 (class 1259 OID 16841)
-- Name: roszdravnadzor_roszdravnadzor_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.roszdravnadzor_roszdravnadzor_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.roszdravnadzor_roszdravnadzor_id_seq OWNER TO postgres;

--
-- TOC entry 5218 (class 0 OID 0)
-- Dependencies: 235
-- Name: roszdravnadzor_roszdravnadzor_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.roszdravnadzor_roszdravnadzor_id_seq OWNED BY app.roszdravnadzor.roszdravnadzor_id;

--
-- TOC entry 254 (class 1259 OID 33092)
-- Name: workers; Type: TABLE; Schema: app; Owner: postgres
--

CREATE TABLE app.workers (
    workers_id integer NOT NULL,
    companies_department_id integer NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    middle_name character varying(50) NOT NULL,
    phone character varying(20) NOT NULL,
    email character varying(100) NOT NULL,
    post_id integer NOT NULL,
    active boolean DEFAULT true,
    hire_date date NOT NULL
);


ALTER TABLE app.workers OWNER TO postgres;

--
-- TOC entry 253 (class 1259 OID 33091)
-- Name: workers_workers_id_seq; Type: SEQUENCE; Schema: app; Owner: postgres
--

CREATE SEQUENCE app.workers_workers_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.workers_workers_id_seq OWNER TO postgres;

--
-- TOC entry 5224 (class 0 OID 0)
-- Dependencies: 253
-- Name: workers_workers_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: postgres
--

ALTER SEQUENCE app.workers_workers_id_seq OWNED BY app.workers.workers_id;

--
-- TOC entry 240 (class 1259 OID 16901)
-- Name: login_log; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.login_log (
    log_id integer NOT NULL,
    login_time timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    username character varying(100) NOT NULL,
    client_ip text NOT NULL
);


ALTER TABLE audit.login_log OWNER TO postgres;

--
-- TOC entry 239 (class 1259 OID 16900)
-- Name: login_log_log_id_seq; Type: SEQUENCE; Schema: audit; Owner: postgres
--

CREATE SEQUENCE audit.login_log_log_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE audit.login_log_log_id_seq OWNER TO postgres;

--
-- TOC entry 5230 (class 0 OID 0)
-- Dependencies: 239
-- Name: login_log_log_id_seq; Type: SEQUENCE OWNED BY; Schema: audit; Owner: postgres
--

ALTER SEQUENCE audit.login_log_log_id_seq OWNED BY audit.login_log.log_id;

--
-- TOC entry 222 (class 1259 OID 16675)
-- Name: department; Type: TABLE; Schema: ref; Owner: postgres
--

CREATE TABLE ref.department (
    department_id integer NOT NULL,
    name character varying(100) NOT NULL
);


ALTER TABLE ref.department OWNER TO postgres;

--
-- TOC entry 221 (class 1259 OID 16674)
-- Name: department_department_id_seq; Type: SEQUENCE; Schema: ref; Owner: postgres
--

CREATE SEQUENCE ref.department_department_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE ref.department_department_id_seq OWNER TO postgres;

--
-- TOC entry 5238 (class 0 OID 0)
-- Dependencies: 221
-- Name: department_department_id_seq; Type: SEQUENCE OWNED BY; Schema: ref; Owner: postgres
--

ALTER SEQUENCE ref.department_department_id_seq OWNED BY ref.department.department_id;

--
-- TOC entry 224 (class 1259 OID 16684)
-- Name: post; Type: TABLE; Schema: ref; Owner: postgres
--

CREATE TABLE ref.post (
    post_id integer NOT NULL,
    name character varying(100) NOT NULL
);


ALTER TABLE ref.post OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 16683)
-- Name: post_post_id_seq; Type: SEQUENCE; Schema: ref; Owner: postgres
--

CREATE SEQUENCE ref.post_post_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE ref.post_post_id_seq OWNER TO postgres;

--
-- TOC entry 5242 (class 0 OID 0)
-- Dependencies: 223
-- Name: post_post_id_seq; Type: SEQUENCE OWNED BY; Schema: ref; Owner: postgres
--

ALTER SEQUENCE ref.post_post_id_seq OWNED BY ref.post.post_id;

--
-- TOC entry 238 (class 1259 OID 16854)
-- Name: recipe; Type: TABLE; Schema: stg; Owner: postgres
--

CREATE TABLE stg.recipe (
    recipe_id integer NOT NULL,
    patient_id integer NOT NULL,
    doctor_id integer NOT NULL,
    diagnosis character varying(200) NOT NULL,
    date_issue date NOT NULL,
    end_date date NOT NULL,
    medicine text NOT NULL
);


ALTER TABLE stg.recipe OWNER TO postgres;

--
-- TOC entry 237 (class 1259 OID 16853)
-- Name: recipe_recipe_id_seq; Type: SEQUENCE; Schema: stg; Owner: postgres
--

CREATE SEQUENCE stg.recipe_recipe_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE stg.recipe_recipe_id_seq OWNER TO postgres;

--
-- TOC entry 5244 (class 0 OID 0)
-- Dependencies: 237
-- Name: recipe_recipe_id_seq; Type: SEQUENCE OWNED BY; Schema: stg; Owner: postgres
--

ALTER SEQUENCE stg.recipe_recipe_id_seq OWNED BY stg.recipe.recipe_id;

--
-- TOC entry 4824 (class 2604 OID 16696)
-- Name: companies company_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies ALTER COLUMN company_id SET DEFAULT nextval('app.companies_company_id_seq'::regclass);

--
-- TOC entry 4825 (class 2604 OID 16707)
-- Name: companies_department companies_department_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies_department ALTER COLUMN companies_department_id SET DEFAULT nextval('app.companies_department_companies_department_id_seq'::regclass);

--
-- TOC entry 4842 (class 2604 OID 33117)
-- Name: dispensing_medications dispensing_medications_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.dispensing_medications ALTER COLUMN dispensing_medications_id SET DEFAULT nextval('app.dispensing_medications_dispensing_medications_id_seq'::regclass);

--
-- TOC entry 4838 (class 2604 OID 33067)
-- Name: doctor doctor_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.doctor ALTER COLUMN doctor_id SET DEFAULT nextval('app.doctor_doctor_id_seq'::regclass);

--
-- TOC entry 4828 (class 2604 OID 16832)
-- Name: licensee licenses_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.licensee ALTER COLUMN licenses_id SET DEFAULT nextval('app.licensee_licenses_id_seq'::regclass);

--
-- TOC entry 4827 (class 2604 OID 16760)
-- Name: medicine medicine_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.medicine ALTER COLUMN medicine_id SET DEFAULT nextval('app.medicine_medicine_id_seq'::regclass);

--
-- TOC entry 4826 (class 2604 OID 16749)
-- Name: partners partners_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.partners ALTER COLUMN partners_id SET DEFAULT nextval('app.partners_partners_id_seq'::regclass);

--
-- TOC entry 4837 (class 2604 OID 33058)
-- Name: patient patient_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.patient ALTER COLUMN patient_id SET DEFAULT nextval('app.patient_patient_id_seq'::regclass);

--
-- TOC entry 4839 (class 2604 OID 33075)
-- Name: recipe recipe_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.recipe ALTER COLUMN recipe_id SET DEFAULT nextval('app.recipe_recipe_id_seq'::regclass);

--
-- TOC entry 4829 (class 2604 OID 16845)
-- Name: roszdravnadzor roszdravnadzor_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.roszdravnadzor ALTER COLUMN roszdravnadzor_id SET DEFAULT nextval('app.roszdravnadzor_roszdravnadzor_id_seq'::regclass);

--
-- TOC entry 4840 (class 2604 OID 33095)
-- Name: workers workers_id; Type: DEFAULT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers ALTER COLUMN workers_id SET DEFAULT nextval('app.workers_workers_id_seq'::regclass);

--
-- TOC entry 4831 (class 2604 OID 16904)
-- Name: login_log log_id; Type: DEFAULT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.login_log ALTER COLUMN log_id SET DEFAULT nextval('audit.login_log_log_id_seq'::regclass);

--
-- TOC entry 4822 (class 2604 OID 16678)
-- Name: department department_id; Type: DEFAULT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.department ALTER COLUMN department_id SET DEFAULT nextval('ref.department_department_id_seq'::regclass);

--
-- TOC entry 4823 (class 2604 OID 16687)
-- Name: post post_id; Type: DEFAULT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.post ALTER COLUMN post_id SET DEFAULT nextval('ref.post_post_id_seq'::regclass);

--
-- TOC entry 4830 (class 2604 OID 16857)
-- Name: recipe recipe_id; Type: DEFAULT; Schema: stg; Owner: postgres
--

ALTER TABLE ONLY stg.recipe ALTER COLUMN recipe_id SET DEFAULT nextval('stg.recipe_recipe_id_seq'::regclass);

--
-- TOC entry 4873 (class 2606 OID 16712)
-- Name: companies_department companies_department_company_id_department_id_key; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies_department
    ADD CONSTRAINT companies_department_company_id_department_id_key UNIQUE (company_id, department_id);

--
-- TOC entry 4875 (class 2606 OID 16710)
-- Name: companies_department companies_department_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies_department
    ADD CONSTRAINT companies_department_pkey PRIMARY KEY (companies_department_id);

--
-- TOC entry 4867 (class 2606 OID 16702)
-- Name: companies companies_name_key; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies
    ADD CONSTRAINT companies_name_key UNIQUE (name);

--
-- TOC entry 4869 (class 2606 OID 16700)
-- Name: companies companies_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies
    ADD CONSTRAINT companies_pkey PRIMARY KEY (company_id);

--
-- TOC entry 4919 (class 2606 OID 33120)
-- Name: dispensing_medications dispensing_medications_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.dispensing_medications
    ADD CONSTRAINT dispensing_medications_pkey PRIMARY KEY (dispensing_medications_id);

--
-- TOC entry 4909 (class 2606 OID 33069)
-- Name: doctor doctor_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.doctor
    ADD CONSTRAINT doctor_pkey PRIMARY KEY (doctor_id);

--
-- TOC entry 4892 (class 2606 OID 16835)
-- Name: licensee licensee_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.licensee
    ADD CONSTRAINT licensee_pkey PRIMARY KEY (licenses_id);

--
-- TOC entry 4888 (class 2606 OID 16763)
-- Name: medicine medicine_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.medicine
    ADD CONSTRAINT medicine_pkey PRIMARY KEY (medicine_id);

--
-- TOC entry 4880 (class 2606 OID 16755)
-- Name: partners partners_name_key; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_name_key UNIQUE (name);

--
-- TOC entry 4882 (class 2606 OID 16753)
-- Name: partners partners_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_pkey PRIMARY KEY (partners_id);

--
-- TOC entry 4907 (class 2606 OID 33062)
-- Name: patient patient_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.patient
    ADD CONSTRAINT patient_pkey PRIMARY KEY (patient_id);

--
-- TOC entry 4911 (class 2606 OID 33080)
-- Name: recipe recipe_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.recipe
    ADD CONSTRAINT recipe_pkey PRIMARY KEY (recipe_id);

--
-- TOC entry 4895 (class 2606 OID 16847)
-- Name: roszdravnadzor roszdravnadzor_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.roszdravnadzor
    ADD CONSTRAINT roszdravnadzor_pkey PRIMARY KEY (roszdravnadzor_id);

--
-- TOC entry 4913 (class 2606 OID 33102)
-- Name: workers workers_email_key; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers
    ADD CONSTRAINT workers_email_key UNIQUE (email);

--
-- TOC entry 4915 (class 2606 OID 33100)
-- Name: workers workers_phone_key; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers
    ADD CONSTRAINT workers_phone_key UNIQUE (phone);

--
-- TOC entry 4917 (class 2606 OID 33098)
-- Name: workers workers_pkey; Type: CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers
    ADD CONSTRAINT workers_pkey PRIMARY KEY (workers_id);

--
-- TOC entry 4899 (class 2606 OID 16909)
-- Name: login_log login_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.login_log
    ADD CONSTRAINT login_log_pkey PRIMARY KEY (log_id);

--
-- TOC entry 4859 (class 2606 OID 16682)
-- Name: department department_name_key; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.department
    ADD CONSTRAINT department_name_key UNIQUE (name);

--
-- TOC entry 4861 (class 2606 OID 16680)
-- Name: department department_pkey; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.department
    ADD CONSTRAINT department_pkey PRIMARY KEY (department_id);

--
-- TOC entry 4863 (class 2606 OID 16691)
-- Name: post post_name_key; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.post
    ADD CONSTRAINT post_name_key UNIQUE (name);

--
-- TOC entry 4865 (class 2606 OID 16689)
-- Name: post post_pkey; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.post
    ADD CONSTRAINT post_pkey PRIMARY KEY (post_id);

--
-- TOC entry 4897 (class 2606 OID 16861)
-- Name: recipe recipe_pkey; Type: CONSTRAINT; Schema: stg; Owner: postgres
--

ALTER TABLE ONLY stg.recipe
    ADD CONSTRAINT recipe_pkey PRIMARY KEY (recipe_id);

--
-- TOC entry 4876 (class 1259 OID 16878)
-- Name: idx_companies_department_expenses; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_companies_department_expenses ON app.companies_department USING btree (expenses_on_average);

--
-- TOC entry 4889 (class 1259 OID 16875)
-- Name: idx_licensee_companies_id; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_licensee_companies_id ON app.licensee USING btree (companies_id);

--
-- TOC entry 4890 (class 1259 OID 41288)
-- Name: idx_licensee_end_date; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_licensee_end_date ON app.licensee USING btree (end_date);

--
-- TOC entry 4883 (class 1259 OID 16868)
-- Name: idx_medicine_company_id; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_medicine_company_id ON app.medicine USING btree (company_id);

--
-- TOC entry 4885 (class 1259 OID 16869)
-- Name: idx_medicine_name; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_medicine_name ON app.medicine USING btree (name);

--
-- TOC entry 4886 (class 1259 OID 16867)
-- Name: idx_medicine_partners_id; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_medicine_partners_id ON app.medicine USING btree (partners_id);

--
-- TOC entry 4893 (class 1259 OID 16876)
-- Name: idx_roszdravnadzor_licenses_id; Type: INDEX; Schema: app; Owner: postgres
--

CREATE INDEX idx_roszdravnadzor_licenses_id ON app.roszdravnadzor USING btree (licenses_id);

--
-- TOC entry 4940 (class 2606 OID 16713)
-- Name: companies_department companies_department_company_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies_department
    ADD CONSTRAINT companies_department_company_id_fkey FOREIGN KEY (company_id) REFERENCES app.companies(company_id);

--
-- TOC entry 4941 (class 2606 OID 16718)
-- Name: companies_department companies_department_department_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.companies_department
    ADD CONSTRAINT companies_department_department_id_fkey FOREIGN KEY (department_id) REFERENCES ref.department(department_id);

--
-- TOC entry 4951 (class 2606 OID 33126)
-- Name: dispensing_medications dispensing_medications_recipe_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.dispensing_medications
    ADD CONSTRAINT dispensing_medications_recipe_id_fkey FOREIGN KEY (recipe_id) REFERENCES app.recipe(recipe_id);

--
-- TOC entry 4952 (class 2606 OID 33121)
-- Name: dispensing_medications dispensing_medications_workers_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.dispensing_medications
    ADD CONSTRAINT dispensing_medications_workers_id_fkey FOREIGN KEY (workers_id) REFERENCES app.workers(workers_id);

--
-- TOC entry 4945 (class 2606 OID 16836)
-- Name: licensee licensee_companies_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.licensee
    ADD CONSTRAINT licensee_companies_id_fkey FOREIGN KEY (companies_id) REFERENCES app.companies(company_id);

--
-- TOC entry 4943 (class 2606 OID 16769)
-- Name: medicine medicine_company_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.medicine
    ADD CONSTRAINT medicine_company_id_fkey FOREIGN KEY (company_id) REFERENCES app.companies(company_id);

--
-- TOC entry 4944 (class 2606 OID 16764)
-- Name: medicine medicine_partners_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.medicine
    ADD CONSTRAINT medicine_partners_id_fkey FOREIGN KEY (partners_id) REFERENCES app.partners(partners_id);

--
-- TOC entry 4947 (class 2606 OID 33086)
-- Name: recipe recipe_doctor_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.recipe
    ADD CONSTRAINT recipe_doctor_id_fkey FOREIGN KEY (doctor_id) REFERENCES app.doctor(doctor_id);

--
-- TOC entry 4948 (class 2606 OID 33081)
-- Name: recipe recipe_patient_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.recipe
    ADD CONSTRAINT recipe_patient_id_fkey FOREIGN KEY (patient_id) REFERENCES app.patient(patient_id);

--
-- TOC entry 4946 (class 2606 OID 16848)
-- Name: roszdravnadzor roszdravnadzor_licenses_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.roszdravnadzor
    ADD CONSTRAINT roszdravnadzor_licenses_id_fkey FOREIGN KEY (licenses_id) REFERENCES app.licensee(licenses_id);

--
-- TOC entry 4949 (class 2606 OID 33103)
-- Name: workers workers_companies_department_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers
    ADD CONSTRAINT workers_companies_department_id_fkey FOREIGN KEY (companies_department_id) REFERENCES app.companies_department(companies_department_id);

--
-- TOC entry 4950 (class 2606 OID 33108)
-- Name: workers workers_post_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: postgres
--

ALTER TABLE ONLY app.workers
    ADD CONSTRAINT workers_post_id_fkey FOREIGN KEY (post_id) REFERENCES ref.post(post_id);

--
-- TOC entry 5175 (class 0 OID 0)
-- Dependencies: 7
-- Name: SCHEMA app; Type: ACL; Schema: -; Owner: postgres
--

GRANT ALL ON SCHEMA app TO app_owner;
GRANT USAGE ON SCHEMA app TO app_reader;
GRANT USAGE ON SCHEMA app TO app_writer;
GRANT ALL ON SCHEMA app TO ddl_admin;
GRANT USAGE ON SCHEMA app TO dml_admin;
GRANT ALL ON SCHEMA app TO security_admin;
GRANT USAGE ON SCHEMA app TO auditor;

--
-- TOC entry 5176 (class 0 OID 0)
-- Dependencies: 4
-- Name: SCHEMA audit; Type: ACL; Schema: -; Owner: postgres
--

GRANT ALL ON SCHEMA audit TO security_admin;
GRANT USAGE ON SCHEMA audit TO auditor;
GRANT USAGE ON SCHEMA audit TO app_owner;
GRANT USAGE ON SCHEMA audit TO app_reader;
GRANT USAGE ON SCHEMA audit TO app_writer;
GRANT USAGE ON SCHEMA audit TO ddl_admin;
GRANT USAGE ON SCHEMA audit TO dml_admin;
GRANT USAGE ON SCHEMA audit TO auditors;

--
-- TOC entry 5177 (class 0 OID 0)
-- Dependencies: 6
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;

--
-- TOC entry 5178 (class 0 OID 0)
-- Dependencies: 8
-- Name: SCHEMA ref; Type: ACL; Schema: -; Owner: postgres
--

GRANT ALL ON SCHEMA ref TO app_owner;
GRANT USAGE ON SCHEMA ref TO app_reader;
GRANT USAGE ON SCHEMA ref TO app_writer;
GRANT ALL ON SCHEMA ref TO ddl_admin;
GRANT USAGE ON SCHEMA ref TO dml_admin;
GRANT ALL ON SCHEMA ref TO security_admin;
GRANT USAGE ON SCHEMA ref TO auditor;

--
-- TOC entry 5179 (class 0 OID 0)
-- Dependencies: 9
-- Name: SCHEMA stg; Type: ACL; Schema: -; Owner: postgres
--

GRANT ALL ON SCHEMA stg TO app_owner;
GRANT ALL ON SCHEMA stg TO ddl_admin;
GRANT USAGE ON SCHEMA stg TO dml_admin;
GRANT ALL ON SCHEMA stg TO security_admin;
GRANT USAGE ON SCHEMA stg TO auditor;

--
-- TOC entry 5192 (class 0 OID 0)
-- Dependencies: 226
-- Name: TABLE companies; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.companies TO app_owner;
GRANT SELECT ON TABLE app.companies TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.companies TO app_writer;
GRANT ALL ON TABLE app.companies TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.companies TO dml_admin;
GRANT SELECT ON TABLE app.companies TO auditor;

--
-- TOC entry 5194 (class 0 OID 0)
-- Dependencies: 225
-- Name: SEQUENCE companies_company_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.companies_company_id_seq TO app_owner;

--
-- TOC entry 5195 (class 0 OID 0)
-- Dependencies: 228
-- Name: TABLE companies_department; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.companies_department TO app_owner;
GRANT SELECT ON TABLE app.companies_department TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.companies_department TO app_writer;
GRANT ALL ON TABLE app.companies_department TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.companies_department TO dml_admin;
GRANT SELECT ON TABLE app.companies_department TO auditor;

--
-- TOC entry 5197 (class 0 OID 0)
-- Dependencies: 227
-- Name: SEQUENCE companies_department_companies_department_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.companies_department_companies_department_id_seq TO app_owner;

--
-- TOC entry 5199 (class 0 OID 0)
-- Dependencies: 256
-- Name: TABLE dispensing_medications; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.dispensing_medications TO auditor;

--
-- TOC entry 5201 (class 0 OID 0)
-- Dependencies: 250
-- Name: TABLE doctor; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.doctor TO auditor;

--
-- TOC entry 5203 (class 0 OID 0)
-- Dependencies: 234
-- Name: TABLE licensee; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.licensee TO app_owner;
GRANT SELECT ON TABLE app.licensee TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.licensee TO app_writer;
GRANT ALL ON TABLE app.licensee TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.licensee TO dml_admin;
GRANT SELECT ON TABLE app.licensee TO auditor;

--
-- TOC entry 5205 (class 0 OID 0)
-- Dependencies: 233
-- Name: SEQUENCE licensee_licenses_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.licensee_licenses_id_seq TO app_owner;

--
-- TOC entry 5206 (class 0 OID 0)
-- Dependencies: 232
-- Name: TABLE medicine; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.medicine TO app_owner;
GRANT SELECT ON TABLE app.medicine TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.medicine TO app_writer;
GRANT ALL ON TABLE app.medicine TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.medicine TO dml_admin;
GRANT SELECT ON TABLE app.medicine TO auditor;

--
-- TOC entry 5208 (class 0 OID 0)
-- Dependencies: 231
-- Name: SEQUENCE medicine_medicine_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.medicine_medicine_id_seq TO app_owner;

--
-- TOC entry 5210 (class 0 OID 0)
-- Dependencies: 230
-- Name: TABLE partners; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.partners TO app_owner;
GRANT SELECT ON TABLE app.partners TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.partners TO app_writer;
GRANT ALL ON TABLE app.partners TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.partners TO dml_admin;
GRANT SELECT ON TABLE app.partners TO auditor;

--
-- TOC entry 5212 (class 0 OID 0)
-- Dependencies: 229
-- Name: SEQUENCE partners_partners_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.partners_partners_id_seq TO app_owner;

--
-- TOC entry 5213 (class 0 OID 0)
-- Dependencies: 248
-- Name: TABLE patient; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.patient TO auditor;

--
-- TOC entry 5215 (class 0 OID 0)
-- Dependencies: 252
-- Name: TABLE recipe; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.recipe TO auditor;

--
-- TOC entry 5217 (class 0 OID 0)
-- Dependencies: 236
-- Name: TABLE roszdravnadzor; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON TABLE app.roszdravnadzor TO app_owner;
GRANT SELECT ON TABLE app.roszdravnadzor TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.roszdravnadzor TO app_writer;
GRANT ALL ON TABLE app.roszdravnadzor TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.roszdravnadzor TO dml_admin;
GRANT SELECT ON TABLE app.roszdravnadzor TO auditor;

--
-- TOC entry 5219 (class 0 OID 0)
-- Dependencies: 235
-- Name: SEQUENCE roszdravnadzor_roszdravnadzor_id_seq; Type: ACL; Schema: app; Owner: postgres
--

GRANT ALL ON SEQUENCE app.roszdravnadzor_roszdravnadzor_id_seq TO app_owner;

--
-- TOC entry 5223 (class 0 OID 0)
-- Dependencies: 254
-- Name: TABLE workers; Type: ACL; Schema: app; Owner: postgres
--

GRANT SELECT ON TABLE app.workers TO auditor;

--
-- TOC entry 5229 (class 0 OID 0)
-- Dependencies: 240
-- Name: TABLE login_log; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON TABLE audit.login_log TO auditor;
GRANT INSERT ON TABLE audit.login_log TO security_admin;

--
-- TOC entry 5231 (class 0 OID 0)
-- Dependencies: 239
-- Name: SEQUENCE login_log_log_id_seq; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT,USAGE ON SEQUENCE audit.login_log_log_id_seq TO security_admin;

--
-- TOC entry 5237 (class 0 OID 0)
-- Dependencies: 222
-- Name: TABLE department; Type: ACL; Schema: ref; Owner: postgres
--

GRANT ALL ON TABLE ref.department TO app_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.department TO app_writer;
GRANT ALL ON TABLE ref.department TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.department TO dml_admin;
GRANT SELECT ON TABLE ref.department TO auditor;

--
-- TOC entry 5241 (class 0 OID 0)
-- Dependencies: 224
-- Name: TABLE post; Type: ACL; Schema: ref; Owner: postgres
--

GRANT ALL ON TABLE ref.post TO app_owner;
GRANT SELECT ON TABLE ref.post TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.post TO app_writer;
GRANT ALL ON TABLE ref.post TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.post TO dml_admin;
GRANT SELECT ON TABLE ref.post TO auditor;

--
-- TOC entry 5243 (class 0 OID 0)
-- Dependencies: 238
-- Name: TABLE recipe; Type: ACL; Schema: stg; Owner: postgres
--

GRANT ALL ON TABLE stg.recipe TO app_owner;
GRANT ALL ON TABLE stg.recipe TO ddl_admin;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE stg.recipe TO dml_admin;
GRANT SELECT ON TABLE stg.recipe TO auditor;

-- Дополнения итоговой версии проекта по данной теме.
REVOKE ALL ON SCHEMA public, app, ref, audit, stg FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA app, ref, audit, stg FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA app, ref, audit, stg FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres,app_owner,ddl_admin,security_admin REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres,app_owner,ddl_admin,security_admin REVOKE ALL ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres,app_owner,ddl_admin,security_admin REVOKE ALL ON SEQUENCES FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA app,audit FROM PUBLIC;

-- Изолированная служебная функция записи подключений: вход регистрируется явным вызовом.
CREATE OR REPLACE FUNCTION audit.connection(usernames text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
BEGIN
 IF usernames IS DISTINCT FROM session_user::text THEN
    RAISE EXCEPTION 'Нельзя регистрировать чужое подключение' USING ERRCODE='42501';
 END IF;
 INSERT INTO audit.login_log(login_time,username,client_ip)
 VALUES(clock_timestamp(),session_user,coalesce(inet_client_addr()::text,'127.0.0.1'));
END $$;
GRANT EXECUTE ON FUNCTION audit.connection(text) TO app_reader,app_writer,auditor,app_owner,security_admin,dml_admin,ddl_admin;

COMMENT ON TABLE app.medicine IS 'Лекарства, сегментация через company_id; удаление writer через JIT';
COMMENT ON TABLE app.patient IS 'Чувствительные данные пациентов; доступ только уполномоченным ролям';

-- Проверки (фрагменты tests.sql; запускать отдельно после init.sql).
-- Заранее проверьте, что используется только учебная база.
SELECT current_database(), current_user, version();
SELECT rolname, rolcanlogin, rolinherit, rolsuper, rolbypassrls FROM pg_roles
WHERE rolname IN ('app_reader','app_writer','app_owner','auditor','ddl_admin','dml_admin','security_admin');
-- Состав членства (17 назначений в исходной базе).
SELECT member::regrole AS login_role,roleid::regrole AS granted_role,inherit_option,set_option
FROM pg_auth_members
WHERE roleid::regrole::text IN ('app_reader','app_writer','app_owner','auditor','ddl_admin','dml_admin','security_admin')
ORDER BY 1,2;

-- Проверка явного логирования имитированного login-сеанса.
SET SESSION AUTHORIZATION network_1_writer;
SELECT audit.connection(session_user::text);
RESET SESSION AUTHORIZATION;
SELECT login_time,username,client_ip FROM audit.login_log ORDER BY log_id DESC LIMIT 1;
