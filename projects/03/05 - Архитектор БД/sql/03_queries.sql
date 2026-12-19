-- Abstracteam. PostgreSQL. Выполнить после 01 и 02.
-- Запросы чтения и демонстрационные операции в транзакции с откатом.
-- На сервере идентификатор пользователя берётся из проверенной сессии,
-- пароль хешируется Argon2id, токен генерируется криптографически стойко.
BEGIN;
-- 1. Каталог: поиск и фильтрация.
SELECT event_id,name,event_type,topic,application_deadline,start_date,end_date,participation_conditions
FROM events WHERE status='published' AND end_date>=CURRENT_DATE
AND (name ILIKE '%цифров%' OR topic ILIKE '%цифров%') AND event_type='hackathon'
ORDER BY application_deadline;
-- 2. Карточка мероприятия и открытые заявки.
SELECT e.name,a.application_id,a.title,a.available_places FROM events e
LEFT JOIN applications a ON a.event_id=e.event_id AND a.status='open' AND e.application_deadline>=CURRENT_DATE
WHERE e.status='published' AND e.name='Цифровой прорыв: студенческий трек';
-- 3. Поиск активных участников по тегу (публичный профиль без контактов).
SELECT DISTINCT u.user_id,u.full_name,p.about,p.study_year FROM users u JOIN student_profiles p USING(user_id)
JOIN user_tags ut USING(user_id) JOIN tags t USING(tag_id)
WHERE u.status='active' AND u.role='student' AND t.name='Python';
-- 4. Общие заявки по тегу (без мероприятия).
SELECT DISTINCT a.application_id,a.title,a.description,a.available_places FROM applications a
JOIN application_tags atg USING(application_id) JOIN tags t USING(tag_id)
JOIN users u ON u.user_id=a.author_id WHERE a.event_id IS NULL AND a.status='open' AND u.status='active' AND t.name='Python';
-- 5. Мои заявки и отклики (пример: Иван).
SELECT a.* FROM applications a JOIN users u ON u.user_id=a.author_id WHERE u.email='ivan@abstracteam.local';
SELECT a.title,r.status,r.message FROM responses r JOIN applications a USING(application_id) JOIN users u ON u.user_id=r.user_id WHERE u.email='ivan@abstracteam.local';
-- 6. Получение откликов автором.
SELECT r.response_id,u.full_name,r.message,r.status FROM responses r JOIN applications a USING(application_id)
JOIN users u ON u.user_id=r.user_id JOIN users au ON au.user_id=a.author_id WHERE au.email='anna@abstracteam.local';
-- 7. Принятие ожидающего отклика (проверки и уменьшение мест атомарны).
SELECT decide_response(a.author_id,r.response_id,'accepted') FROM responses r JOIN applications a USING(application_id)
JOIN users u ON u.user_id=r.user_id WHERE a.title='Ищем ML-инженера в команду' AND u.email='ivan@abstracteam.local' AND r.status='pending';
-- 8. Состав команды: автор и принятые кандидаты. Контакты только автору и принятому кандидату друг о друге.
SELECT a.title,u.full_name FROM applications a JOIN users u ON u.user_id=a.author_id
UNION ALL SELECT a.title,u.full_name FROM responses r JOIN applications a USING(application_id) JOIN users u ON u.user_id=r.user_id WHERE r.status='accepted';
SELECT u.full_name,u.email,p.telegram FROM responses r JOIN applications a USING(application_id)
JOIN users u ON u.user_id=r.user_id JOIN student_profiles p ON p.user_id=u.user_id
WHERE r.status='accepted' AND a.author_id=(SELECT user_id FROM users WHERE email='anna@abstracteam.local');
-- Контакты автора для принятого кандидата.
SELECT u.full_name,u.email,p.telegram FROM responses r JOIN applications a USING(application_id)
JOIN users u ON u.user_id=a.author_id JOIN student_profiles p ON p.user_id=u.user_id
WHERE r.status='accepted' AND r.user_id=(SELECT user_id FROM users WHERE email='ivan@abstracteam.local');
-- 9. Уведомления и идентификаторы для перехода.
SELECT n.notification_id,n.title,n.body,n.read_at,n.event_id,n.application_id,n.response_id FROM notifications n JOIN users u USING(user_id)
WHERE u.email='ivan@abstracteam.local' AND n.channel='in_app' ORDER BY n.created_at DESC;
UPDATE notifications SET read_at=CURRENT_TIMESTAMP WHERE channel='in_app' AND read_at IS NULL AND user_id=(SELECT user_id FROM users WHERE email='ivan@abstracteam.local');
-- 10. Настройки: общий email-переключатель и отдельные категории для двух каналов.
INSERT INTO notification_settings(user_id,channel,category,is_enabled)
SELECT user_id,'email','all',FALSE FROM users WHERE email='ivan@abstracteam.local'
ON CONFLICT(user_id,channel,category) DO UPDATE SET is_enabled=EXCLUDED.is_enabled;
-- 11. Регистрация (демонстрационные заглушки, не для эксплуатации).
INSERT INTO users(full_name,email,password_hash) VALUES ('Тестовый студент','new@abstracteam.local','demo_hash_new');
INSERT INTO account_activation_tokens(user_id,token_hash,expires_at) SELECT user_id,'demo_token_new',CURRENT_TIMESTAMP+INTERVAL '24 hours' FROM users WHERE email='new@abstracteam.local';
-- 12. Активация: блокировка аккаунта, однократное использование токена, создание профиля.
WITH eligible AS (SELECT u.user_id FROM users u JOIN account_activation_tokens t USING(user_id) WHERE t.token_hash='demo_token_new' AND u.status='inactive' AND t.used_at IS NULL AND t.expires_at>CURRENT_TIMESTAMP FOR UPDATE OF u,t),
used AS (UPDATE account_activation_tokens t SET used_at=CURRENT_TIMESTAMP FROM eligible e WHERE t.user_id=e.user_id RETURNING t.user_id),
activated AS (UPDATE users u SET status='active' FROM used t WHERE u.user_id=t.user_id RETURNING u.user_id)
INSERT INTO student_profiles(user_id) SELECT user_id FROM activated ON CONFLICT DO NOTHING;
-- 13. Данные для авторизации: пароль проверяется сервером, хеш не возвращается клиенту.
SELECT user_id,password_hash,role,status FROM users WHERE lower(email)=lower('ivan@abstracteam.local') AND status='active';
-- 14. Новая общая заявка и её тег.
WITH a AS (INSERT INTO applications(author_id,title,description,available_places) SELECT user_id,'Демо: учебный проект','Поиск соавтора',1 FROM users WHERE email='new@abstracteam.local' RETURNING application_id)
INSERT INTO application_tags(application_id,tag_id) SELECT a.application_id,t.tag_id FROM a CROSS JOIN tags t WHERE t.name='Python' AND t.category='technology_stack';
-- 15. Новый отклик.
INSERT INTO responses(application_id,user_id,message) SELECT a.application_id,u.user_id,'Готов участвовать' FROM applications a CROSS JOIN users u WHERE a.title='Демо: учебный проект' AND u.email='ivan@abstracteam.local';
-- 16. Отклонение отклика.
SELECT decide_response(a.author_id,r.response_id,'rejected') FROM responses r JOIN applications a USING(application_id) WHERE a.title='Демо: учебный проект';
-- 17. Редактирование и закрытие своей заявки.
UPDATE applications SET description='Набор завершён',status='closed' WHERE title='Демо: учебный проект' AND author_id=(SELECT user_id FROM users WHERE email='new@abstracteam.local');
-- 18. Административные операции (в API требуется роль admin).
UPDATE events SET participation_conditions='Команда из студентов' WHERE name='Цифровой прорыв: студенческий трек';
INSERT INTO tags(name,category) VALUES ('Демо-тег','interest');
UPDATE tags SET name='Демо-тег обновлён' WHERE name='Демо-тег' AND category='interest';
DELETE FROM tags WHERE name='Демо-тег обновлён' AND category='interest';
UPDATE users SET status='blocked' WHERE email='new@abstracteam.local';
-- 18а. Изменение профиля и тегов (сессия студента).
UPDATE student_profiles SET about='Учебный проект по анализу данных',study_year=3,telegram='@ivan_t' WHERE user_id=(SELECT user_id FROM users WHERE email='ivan@abstracteam.local');
INSERT INTO user_tags(user_id,tag_id) SELECT u.user_id,t.tag_id FROM users u CROSS JOIN tags t WHERE u.email='ivan@abstracteam.local' AND t.category='technology_stack' AND t.name='Python' ON CONFLICT DO NOTHING;
-- 18б. Получатели новой заявки: совпадение тегов или связь с тем же мероприятием.
-- В реальном API этот запрос выполняется после фиксации новой заявки.
WITH target AS (SELECT * FROM applications WHERE title='Ищем ML-инженера в команду'),
recipients AS (
 SELECT DISTINCT u.user_id,t.application_id FROM users u JOIN student_profiles p USING(user_id) CROSS JOIN target t
 WHERE u.role='student' AND u.status='active' AND u.user_id<>t.author_id AND (
 EXISTS (SELECT 1 FROM user_tags ut JOIN application_tags atg USING(tag_id) WHERE ut.user_id=u.user_id AND atg.application_id=t.application_id)
 OR (t.event_id IS NOT NULL AND EXISTS (SELECT 1 FROM applications a LEFT JOIN responses r USING(application_id) WHERE a.event_id=t.event_id AND (a.author_id=u.user_id OR r.user_id=u.user_id)))
 )
), channels AS (SELECT r.*,c.channel FROM recipients r CROSS JOIN (VALUES ('in_app'),('email')) c(channel)
 WHERE COALESCE((SELECT is_enabled FROM notification_settings n WHERE n.user_id=r.user_id AND n.channel=c.channel AND n.category='new_application'),TRUE)
 AND (c.channel='in_app' OR COALESCE((SELECT is_enabled FROM notification_settings n WHERE n.user_id=r.user_id AND n.channel='email' AND n.category='all'),FALSE)))
INSERT INTO notifications(user_id,category,channel,title,body,application_id)
SELECT user_id,'new_application',channel,'Новая заявка','Опубликована подходящая заявка',application_id FROM channels;
-- 18в. Получатели изменения мероприятия: авторы и откликнувшиеся, без дублей.
SELECT DISTINCT u.user_id,u.full_name FROM users u JOIN student_profiles p USING(user_id)
JOIN applications a ON a.author_id=u.user_id OR EXISTS (SELECT 1 FROM responses r WHERE r.application_id=a.application_id AND r.user_id=u.user_id)
JOIN events e USING(event_id) WHERE e.name='Цифровой прорыв: студенческий трек' AND u.status='active';
-- 18г. Синхронное переключение категории для обоих каналов.
INSERT INTO notification_settings(user_id,channel,category,is_enabled)
SELECT u.user_id,c.channel,'event_changed',FALSE FROM users u CROSS JOIN (VALUES ('email'),('in_app')) c(channel) WHERE u.email='ivan@abstracteam.local'
ON CONFLICT(user_id,channel,category) DO UPDATE SET is_enabled=EXCLUDED.is_enabled;
-- 19. Ежедневная актуализация.
SELECT refresh_event_statuses();
-- 20. Проверка целостности: результат должен быть пустым.
SELECT * FROM applications WHERE available_places<0 OR (available_places=0 AND status='open');
ROLLBACK;
