# Обоснование ограничений (FOOD-101)

Схема: `gadzhiev_food`. Имена и состав таблиц соответствуют ERD. Типы `date`, `time` и `timestamp` без часового пояса соответствуют BR-11.2.

## Enum-типы

| Тип | Значения | BR |
|---|---|---|
| restaurant_status | активен, неактивен | BR-4.3 |
| product_status | доступно, нет_в_наличии, архив | BR-5.5 |
| courier_status | свободен, занят, на_доставке, уволен | BR-6.2 |
| order_status | создан, готовится, в_доставке, доставлен, отменён | BR-7.7 |
| order_pay_status | ожидает, оплачен, ошибка | BR-7.9 |
| payment_status | успех, ошибка, в_обработке | BR-8.2 |
| payment_type | карта, наличные, безнал | BR-8.2 |
| review_entity_type | блюдо, ресторан, заказ | BR-9.1 |

## Ловушки

1. **Payment.** Кроме ключей, добавлены `pay_type` (тип), `amount` (сумма), `transaction_number` (внешний идентификатор), `transaction_timestamp` (дата и время), `status` (статус). Тип оплаты находится только в `payment`, поскольку каждая попытка может иметь свой способ оплаты (BR-8.2, BR-8.6). Номера транзакций уникальны; карточные данные не хранятся (BR-8.3, BR-8.5). Частичный уникальный индекс не допускает две успешные попытки одного заказа (BR-8.1); пока успешной попытки нет, заказ может иметь статус «ожидает» или «ошибка» согласно BR-8.7.
2. **Адрес заказа.** Составной FK `"order"(client_id, address_id) → client_address(client_id, address_id)` гарантирует принадлежность адреса клиенту (BR-7.4).
3. **Ресторан заказа.** В `order_structure` хранятся только ключи заказа и блюда и количество. Триггер `order_structure_check` сравнивает рестораны блюда и заказа. Изменение ресторана в блюде или заказе также проверяется, чтобы не нарушить BR-7.3.
4. **Отзыв.** Используется полиморфная пара `entity_type, entity_id`. Один FK не может ссылаться на разные таблицы, поэтому триггер `review_entity_check` проверяет блюдо в составе заказа, ресторан в заказе или совпадение с самим заказом; составной FK по заказу и клиенту проверяет автора. Изменение состава и ресторана заказа проверяется отдельно. BR-9.1, BR-9.2, BR-9.5.

## CHECK-ограничения

| Таблица | Столбец/столбцы | Условие | BR | Обоснование |
|---|---|---|---|---|
| client | password | password ~ '^[0-9a-f]{32}$' | BR-2.3 | MD5 записывается 32 шестнадцатеричными символами |
| restaurant | rating | BETWEEN 0 AND 5 | BR-4.2 | Допустимый диапазон рейтинга |
| restaurant | work_start, work_end | work_end > work_start | BR-4.4 | Закрытие после открытия |
| courier | coefficient | BETWEEN 0.1 AND 0.5 | BR-6.4 | Допустимый коэффициент |
| courier | status, dismissal_date | status <> 'уволен' OR dismissal_date IS NOT NULL | BR-6.3 | При увольнении обязательна дата |
| courier | hire_date, dismissal_date | dismissal_date >= hire_date | BR-6.1, BR-6.3 | Увольнение не предшествует найму |
| courier_pay | year | year > 0 | BR-10.2 | Положительный календарный год |
| courier_pay | month | BETWEEN 1 AND 12 | BR-10.2 | Выплата за календарный месяц |
| courier_pay | amount | amount >= 0 | BR-10.4 | Зарплата неотрицательна |
| courier_pay | coefficient_used | BETWEEN 0.1 AND 0.5 | BR-6.4, BR-10.2 | Храним применённый допустимый коэффициент |
| product | price | price >= 0 | BR-5.3 | Цена неотрицательна |
| product | rating | BETWEEN 0 AND 5 | BR-5.4 | Допустимый диапазон рейтинга |
| order | order_amount | order_amount >= 0 | BR-5.3, BR-7.10 | Сумма стоимости блюд неотрицательна |
| order | total_amount | total_amount >= 1000 | BR-1.8, BR-7.11 | Минимальная сумма с комиссией |
| order | status, delivery_timestamp | status <> 'доставлен' OR delivery_timestamp IS NOT NULL | BR-7.12 | Для доставленного заказа время доставки обязательно |
| order | order_timestamp, delivery_timestamp | delivery_timestamp >= order_timestamp | BR-7.13 | Доставка не раньше создания |
| order_structure | quantity | quantity > 0 | BR-7.15 | Количество положительное, дробные значения допустимы |
| review | rating | BETWEEN 1 AND 5 | BR-9.4 | Допустимый диапазон оценки |

## UNIQUE и составные ключи

| Таблица | Столбцы | BR | Обоснование |
|---|---|---|---|
| client | login | BR-2.2 | Уникальный логин |
| client | phone_number | BR-2.2 | Уникальный телефон клиента |
| address | street, house_number, apartment_office (NULLS NOT DISTINCT) | BR-3.1–BR-3.4 | Один физический адрес представлен одной строкой, в том числе без номера квартиры |
| client_address | client_id, address_id (PK) | BR-2.4, BR-2.5 | Одна привязка на пару клиент–адрес |
| restaurant | address_id | BR-3.3, BR-3.4 | Два ресторана не делят физический адрес |
| order | order_id, client_id | BR-9.2 | Ключ для составного FK отзыва, подтверждающего автора заказа |
| courier_pay | year, month, courier_id (PK) | BR-10.3 | Одна выплата за месяц на курьера |
| payment | transaction_number | BR-8.3 | Внешний идентификатор транзакции уникален |
| payment | order_id WHERE status = 'успех' (уникальный индекс) | BR-8.1 | Не более одной успешной попытки |
| order_structure | order_id, product_id (PK) | BR-7.16 | Одно блюдо встречается в заказе один раз |
| review | order_id, entity_type, entity_id | BR-9.5 | Не более одного отзыва на объект в рамках заказа |

## FK-ограничения

| Таблица | Столбцы | → Таблица (столбцы) | BR | Обоснование |
|---|---|---|---|---|
| client_address | client_id | client(client_id) | BR-2.4 | Действительный клиент |
| client_address | address_id | address(address_id) | BR-2.4, BR-3.4 | Действительный адрес |
| restaurant | address_id | address(address_id) | BR-3.3 | У ресторана есть адрес |
| courier_pay | courier_id | courier(courier_id) | BR-10.1, BR-10.2 | Зарплата относится к курьеру |
| product | restaurant_id | restaurant(restaurant_id) | BR-5.1 | Блюдо одного ресторана |
| product | product_category_id | product_category(product_category_id) | BR-5.1 | Блюдо одной категории |
| order | client_id | client(client_id) | BR-7.1, BR-7.2 | Заказ связан с клиентом |
| order | restaurant_id | restaurant(restaurant_id) | BR-7.2 | Заказ связан с рестораном |
| order | courier_id | courier(courier_id) | BR-7.5 | Заказ связан с курьером |
| order | address_id | address(address_id) | BR-7.4 | Ссылка на существующий адрес |
| order | client_id, address_id | client_address(client_id, address_id) | BR-7.4 | Адрес принадлежит клиенту |
| payment | order_id | order(order_id) | BR-8.1 | Попытка оплаты конкретного заказа |
| order_structure | order_id | order(order_id) | BR-7.14 | Позиция конкретного заказа |
| order_structure | product_id | product(product_id) | BR-7.14 | Позиция с существующим блюдом |
| review | order_id | order(order_id) | BR-9.2 | Отзыв связан с заказом |
| review | client_id | client(client_id) | BR-9.2 | Отзыв связан с клиентом |
| review | order_id, client_id | order(order_id, client_id) | BR-9.2 | Автор отзыва является клиентом заказа |

Все FK используют обычное ограничительное поведение (NO ACTION): удаление клиента или ресторана не удаляет адрес (BR-3.5); связанные исторические данные не становятся «сиротами».

## NOT NULL (обязательно)

PK и обязательные FK здесь не дублируются. BR-11.3 требует обязательности остальных атрибутов, если нет прямого разрешения на NULL.

| Таблица | Столбцы | BR |
|---|---|---|
| client | login, password, phone_number | BR-2.1–BR-2.3 |
| address | street, house_number | BR-3.1 |
| restaurant | restaurant_name, description, work_start, work_end, company_details, status | BR-4.1, BR-4.3–BR-4.5 |
| courier | fio, phone_number, status, hire_date, coefficient | BR-6.1–BR-6.5 |
| courier_pay | amount, coefficient_used | BR-10.2 |
| product_category | product_category_name | BR-5.7 |
| product | product_name, price, status, description | BR-5.2–BR-5.5 |
| order | order_timestamp, order_amount, status, pay_status, description | BR-7.1, BR-7.6–BR-7.12, BR-11.3, ERD |
| payment | pay_type, amount, transaction_number, transaction_timestamp, status | BR-8.2–BR-8.4 |
| order_structure | quantity | BR-7.14, BR-7.15 |
| review | entity_id, entity_type, review_timestamp, description, rating | BR-9.1–BR-9.4 |

## NULL (осознанно разрешено)

| Таблица | Столбец | BR | Почему NULL |
|---|---|---|---|
| address | apartment_office | BR-3.2 | Частные дома и отдельные входы |
| product | photo_url | BR-5.6 | Фотография необязательна |
| review | photo_url | BR-9.3 | Фотография необязательна |
| courier | dismissal_date | BR-6.3 | Работающий курьер может не иметь даты увольнения |
| order | delivery_timestamp | BR-7.12 | Заказ ещё может не быть доставлен |
| product, restaurant | rating | BR-9.7 | Нет отзывов — нет агрегированного рейтинга |

## DEFAULT и GENERATED

| Таблица | Столбец | Что | Обоснование |
|---|---|---|---|
| Все сущности с самостоятельным ID | первичный UUID-ключ | DEFAULT exts.uuid_generate_v4() | BR-11.1; сервер сам генерирует ID |
| courier | coefficient | DEFAULT 0.1 | BR-6.5, начальный коэффициент |
| order | pay_status | DEFAULT 'ожидает' | BR-8.7, пока нет попыток оплаты |
| order | commission | GENERATED ALWAYS AS (round(order_amount * 0.10, 2)) STORED | BR-1.4, BR-7.10 |
| order | total_amount | GENERATED ALWAYS AS (order_amount + round(order_amount * 0.10, 2)) STORED | BR-7.10; PostgreSQL не разрешает ссылаться на другой GENERATED-столбец |

`commission` и `total_amount` не могут быть NULL из-за обязательного `order_amount` и формул. Денежные суммы округляются до копеек, рейтинги — до двух знаков; коэффициент хранится с двумя десятичными знаками (BR-11.6). Телефон допускает 12 символов (например, +7 и 10 цифр).

## Межтабличные правила и расчёты

- BR-7.14: отложенные constraint-триггеры проверяют наличие хотя бы одной позиции к окончанию транзакции; заказ и позиции необходимо вставить в одной транзакции.
- BR-8.4: `payment_amount_check` проверяет сумму попытки и `order_update_check` запрещает изменение итога оплачиваемого заказа, нарушающее равенство.
- BR-8.7: триггеры платежей и заказа устанавливают `pay_status` по попыткам. Если попыток нет, состояние — «ожидает».
- BR-9.6, BR-9.7: `rating_change` пересчитывает среднее для прежнего и нового объекта при INSERT/UPDATE/DELETE; при отсутствии отзывов среднее NULL. У заказа такого агрегата нет.
- BR-6.6, BR-10.7 и BR-11.7 обеспечиваются генератором. В каждой новой группе данные независимы от уже созданных записей. Шесть месяцев считаются как пять предыдущих календарных месяцев и текущий месяц, согласно примеру в `samples/all_examples.sql`.

## Нормализация (3НФ)

Справочники клиентов, адресов, ресторанов, курьеров, категорий, блюд разделены. Связи M:N представлены отдельными таблицами; количество в позиции зависит от пары ключей заказа и блюда, данные выплаты — от курьера, года и месяца. Не повторяются реквизиты клиента, ресторана и блюд в связанных строках. Сумма и статус платежа относятся к конкретной попытке, а не к её способу. Атрибуты отзыва относятся к отзыву одного объекта. Все идентификаторы связей — UUID.

Комиссия и итоговая сумма зависят от суммы заказа, поэтому хранятся вычисляемыми столбцами, а не независимо вводимыми значениями. Агрегированный статус оплаты и рейтинги блюд и ресторанов — предусмотренная контрактом денормализация: их поддерживают триггеры, чтобы не вычислять среднее и статус при чтении каждой записи. Сумма оформления заказа хранится как зафиксированная стоимость блюд. Полиморфный отзыв не добавляет транзитивной зависимости, его ссылка проверяется триггером.

**Уточнение по контракту.** BR-9.7 требует NULL до появления отзывов, но FOOD-104/E.1 прямо требует передавать `p_rating` при добавлении блюда (в примере 4.5). Генератор создаёт блюда с NULL, `add_product` сохраняет переданное начальное значение по контракту; последующие изменения отзывов всегда устанавливают фактическое среднее или NULL. Email из примеров SQL не добавлялся, так как BR-2.1, BR-2.2 и ERD требуют логин и телефон, а не email.
