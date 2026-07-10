import duckdb
import pandas as pd
import streamlit as st

# Настраиваем внешний вид приложения
st.set_page_config(page_title="medINFO Клиника", page_icon="🏥", layout="centered")

st.title("🏥 Система medINFO v1.0")
st.caption("Интерактивный интерфейс для работы с пациентами и OLAP-кубом")


# Функция безопасного подключения (только для чтения, чтобы не заблокировать БД)
def run_query(query):
    # read_only=True позволяет нескольким приложениям одновременно смотреть в БД
    conn = duckdb.connect("med_bd/medINFO.duckdb", read_only=True)
    df = conn.execute(query).fetchdf()
    conn.close()
    return df


# --- ВЫБОР РЕЖИМА (МЕНЮ) ---
page = st.radio("Выберите раздел:", ["👥 Пациенты", "📋 Реестр Медкарт", "📊 OLAP-Аналитика"], horizontal=True)

st.markdown("---")

# --- ВКЛАДКА: ПАЦИЕНТЫ ---
if page == "👥 Пациенты":
    st.subheader("Список зарегистрированных пациентов")

    # Достаем пациентов
    df_patients = run_query("SELECT patient_id, fio, snils, medical_card_id, age_group, gender FROM dim_patients")

    # Показываем таблицу пациентов
    st.dataframe(df_patients, use_container_width=True, hide_index=True)

    st.markdown("### 🔎 Поиск и открытие электронной карты")

    # Получаем список уникальных номеров карт
    card_ids = df_patients["medical_card_id"].unique().tolist()

    # ОДНО ЕДИНСТВЕННОЕ ПОЛЕ: совмещает ввод, плейсхолдер и выпадающие подсказки
    selected_card = st.selectbox(
        "Введите или выберите номер медкарты:",
        options=card_ids,
        index=None,  # Важно: благодаря этому активен placeholder, а не первая карта
        placeholder="Начните вводить номер карты..."  # Исчезает при вводе/выборе
    )

    # Логика открытия карты (срабатывает, как только выбор сделан)
    if selected_card is not None:
        df_card = run_query(f"SELECT * FROM dim_medical_cards WHERE card_id = {selected_card}")

        if not df_card.empty:
            st.markdown("")  # Отступ
            with st.container(border=True):
                st.markdown(f"📂 **Электронная медкарта №{selected_card}**")
                st.markdown(f"**👤 Пациент:** {df_card.iloc[0]['patient_fio_slice']}")
                st.markdown(f"**🩺 Основной диагноз:** {df_card.iloc[0]['primary_diagnosis']}")

# --- ВКЛАДКА: МЕДКАРТЫ ---
elif page == "📋 Реестр Медкарт":
    st.subheader("Все медицинские карты в системе")
    df_cards = run_query("SELECT * FROM dim_medical_cards")
    st.dataframe(df_cards, use_container_width=True, hide_index=True)

# --- ВКЛАДКА: АНАЛИТИКА ---
elif page == "📊 OLAP-Аналитика":
    st.subheader("Аналитический срез из OLAP-куба")

    # Берем срез по диагнозам из нашего куба v_medical_olap_cube
    df_olap = run_query("""
        SELECT primary_diagnosis, total_revenue, total_appointments 
        FROM v_medical_olap_cube 
        WHERE primary_diagnosis IS NOT NULL AND year IS NULL AND specialty IS NULL
    """)

    # Строим график выручки по диагнозам прямо в Streamlit!
    st.write("Выручка клиники в разрезе заболеваний:")
    st.bar_chart(data=df_olap, x="primary_diagnosis", y="total_revenue")

    # Показываем сухие цифры под графиком
    st.write("Сводная таблица:")
    st.dataframe(df_olap, use_container_width=True, hide_index=True)
