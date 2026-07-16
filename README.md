# med_automatization_BMM
репозиторий для разработки сервиса автоматизации медицинских процессов в крупной многопрофильной медицинской сети

# локальный запуск
1. поднять БД: `docker run --name clinic-db -e POSTGRES_USER=postgres -e POSTGRES_DB=clinic -e POSTGRES_PASSWORD=postgres -p 5435:5432 -d postgres:16`
2. запустить db_init.py