import psycopg2
import os
import sys

# Конфигурация подключения (используйте учетную запись суперадмина для создания таблиц)
DB_CONFIG = {
    "host": "127.0.0.1",
    "database": "clinic_bot_db",
    "user": "postgres",
    "password": "123",
    "port": "5432",
    "sslmode": "disable"
}

SCHEMA_FILE = "database/clinic_schema.sql"
EXAMPLES_FILE = "database/clinic_examples.sql"


def run_sql_file(conn, filepath):
    with open(filepath, "r", encoding="utf-8") as f:
        sql_commands = f.read()

    if not sql_commands.strip():
        print(f"Файл {filepath} пуст, пропускаем.")
        return

    cursor = conn.cursor()
    try:
        cursor.execute(sql_commands)
        print(f"Файл {filepath} успешно выполнен.")
    except psycopg2.errors.Error as e:
        print(f"Ошибка при выполнении {filepath}: {e}")
        conn.rollback()
        raise
    finally:
        cursor.close()


def main():
    try:
        conn = psycopg2.connect(**DB_CONFIG)
        conn.autocommit = True
        print(f"Успешное подключение к БД")
    except Exception as e:
        print(f"Ошибка подключения к БД: {e}")
        sys.exit(1)

    try:
        run_sql_file(conn, SCHEMA_FILE)
        if os.path.exists(EXAMPLES_FILE):
            run_sql_file(conn, EXAMPLES_FILE)
        else:
            print(f"Файл с примерами {EXAMPLES_FILE} не найден, пропускаем.")
        print("Развёртывание базы данных завершено.")
    except Exception as e:
        print(f"[Ошибка] Не удалось инициализировать базу данных: {e}")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
