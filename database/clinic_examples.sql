-- ============================================================================
--  Регулировщик — примеры запросов по всем сценариям.
--  Предполагается, что применён clinic_schema.sql.
--  $1, $2 ... — плейсхолдеры параметров приложения (prepared statements).
-- ============================================================================
SET search_path = clinic, public;

-- ============================================================================
--  СЦЕНАРИЙ 1. Регистрация пациента
-- ============================================================================
-- Полная регистрация. Уникальность паспорта/telegram гарантируют частичные
-- уникальные индексы; при конфликте вернётся ошибка duplicate key.
INSERT INTO patients (last_name, first_name, middle_name, birth_date,
                      passport, telegram_id, telegram_username, phone)
VALUES ('Сидоров','Алексей','Петрович','1985-03-12',
        '4510123456', 111222333, 'alex_sid', '+79161234567')
RETURNING id;

-- Пациент «из Telegram» без паспорта — это допустимо (passport NULL).
INSERT INTO patients (last_name, first_name, birth_date, telegram_id, telegram_username)
VALUES ('Кузнецова','Ольга','1990-07-01', 444555666, 'olga_k')
RETURNING id;

-- Идемпотентная регистрация по telegram_id (не плодить дубли при повторе):
-- INSERT ... ON CONFLICT требует уникального индекса как арбитра.
INSERT INTO patients (last_name, first_name, birth_date, telegram_id, telegram_username)
VALUES ('Кузнецова','Ольга','1990-07-01', 444555666, 'olga_k')
ON CONFLICT (telegram_id) WHERE telegram_id IS NOT NULL
DO UPDATE SET telegram_username = EXCLUDED.telegram_username
RETURNING id;

-- ============================================================================
--  СЦЕНАРИЙ 2. Получение пациента по паспорту или Telegram
--  Использует uq_patients_passport / uq_patients_telegram_id /
--  uq_patients_telegram_username (Index Scan).
-- ============================================================================
SELECT * FROM patients WHERE passport = $1;                         -- по паспорту
SELECT * FROM patients WHERE telegram_id = $1;                    -- по telegram id
SELECT * FROM patients WHERE lower(telegram_username) = lower($1);-- по @username

-- ============================================================================
--  СЦЕНАРИЙ 3. Поиск врача по имени (однофамильцы -> список)
--  ILIKE '%...%' обслуживается GIN-индексом idx_doctors_full_name_trgm.
-- ============================================================================
SELECT d.id,
       d.last_name, d.first_name, d.middle_name,
       array_agg(sp.name ORDER BY sp.name)
         FILTER (WHERE sp.id IS NOT NULL) AS specialties
FROM doctors d
LEFT JOIN doctor_specialties ds ON ds.doctor_id = d.id
LEFT JOIN specialties        sp ON sp.id = ds.specialty_id
WHERE d.is_active
  AND d.full_name ILIKE '%' || $1 || '%'
GROUP BY d.id
ORDER BY d.last_name, d.first_name;

-- ============================================================================
--  СЦЕНАРИЙ 4 и 6 (запись). Безопасная запись на ближайший свободный слот.
--  Вариант «А» — через функцию (рекомендуется; вся логика и блокировки внутри):
-- ============================================================================
SELECT *
FROM book_nearest_slot(
        p_patient_id   := $1,
        p_specialty_id := (SELECT id FROM specialties WHERE code = $2),
        p_from         := now(),
        p_notes        := $3
);

-- Вариант «Б» — та же логика «руками» в явной транзакции (для понимания):
-- КЛЮЧ: FOR UPDATE OF s SKIP LOCKED — параллельные транзакции берут РАЗНЫЕ
-- слоты и не блокируют друг друга; частичный уникальный индекс
-- uq_appt_active_slot — жёсткий барьер на случай гонки в обход блокировки.
BEGIN;
    WITH free_slot AS (
        SELECT s.id
        FROM slots s
        JOIN doctor_specialties ds ON ds.doctor_id = s.doctor_id
        WHERE ds.specialty_id = (SELECT id FROM specialties WHERE code = $2)
          AND s.is_available
          AND s.starts_at >= now()
          AND NOT EXISTS (
                SELECT 1 FROM appointments a
                WHERE a.slot_id = s.id AND a.status <> 'cancelled')
        ORDER BY s.starts_at
        FOR UPDATE OF s SKIP LOCKED
        LIMIT 1
    )
    INSERT INTO appointments (slot_id, patient_id, specialty_id, status)
    SELECT id, $1, (SELECT id FROM specialties WHERE code = $2), 'booked'
    FROM free_slot
    RETURNING *;
COMMIT;
-- Если free_slot пуст — INSERT вставит 0 строк (свободных слотов нет);
-- приложение трактует пустой RETURNING как «нет окошек».

-- ============================================================================
--  СЦЕНАРИЙ 5. Все записи пациента
-- ============================================================================
SELECT a.id,
       s.starts_at, s.ends_at,
       d.last_name || ' ' || d.first_name
         || coalesce(' ' || d.middle_name, '') AS doctor,
       sp.name  AS specialty,
       a.status
FROM appointments a
JOIN slots       s  ON s.id  = a.slot_id
JOIN doctors     d  ON d.id  = s.doctor_id
JOIN specialties sp ON sp.id = a.specialty_id
WHERE a.patient_id = $1
ORDER BY s.starts_at DESC;

-- ============================================================================
--  СЦЕНАРИЙ 6. Записи врача за период  [$2; $3)
--  Использует idx_slots_doctor_start.
-- ============================================================================
SELECT a.id,
       s.starts_at, s.ends_at,
       p.last_name || ' ' || p.first_name AS patient,
       sp.name  AS specialty,
       a.status
FROM appointments a
JOIN slots       s  ON s.id  = a.slot_id
JOIN patients    p  ON p.id  = a.patient_id
JOIN specialties sp ON sp.id = a.specialty_id
WHERE s.doctor_id = $1
  AND s.starts_at >= $2      -- начало периода (timestamptz)
  AND s.starts_at <  $3      -- конец периода (полуинтервал)
ORDER BY s.starts_at;

-- ============================================================================
--  Отмена записи (мягкая) — регистратор/админ
-- ============================================================================
SELECT * FROM cancel_appointment($1, $2);   -- $1 = appointment_id, $2 = причина

-- ============================================================================
--  Настройка реальных логин-учёток (пример; выполняет админ БД).
--  Групповые роли уже созданы в схеме. Пароли — из секрет-менеджера, не в коде.
-- ============================================================================
-- CREATE ROLE bot_svc      LOGIN PASSWORD :'bot_pw';
-- CREATE ROLE reg_ivanova  LOGIN PASSWORD :'reg_pw';
-- CREATE ROLE db_admin      LOGIN PASSWORD :'adm_pw';
-- GRANT ai_bot_registrar TO bot_svc;
-- GRANT registrar        TO reg_ivanova;
-- GRANT admin            TO db_admin;
-- Роли наследуют права по умолчанию (INHERIT); если создать с NOINHERIT —
-- потребуется SET ROLE перед работой.
