set search_path to gadzhiev_food, exts;

create procedure add_product(
    p_restaurant_id uuid,
    p_product_category_id uuid,
    p_name varchar,
    p_price numeric,
    p_rating numeric,
    p_status product_status,
    p_description text,
    p_photo_url text default null
)
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if not exists (select 1 from restaurant where restaurant_id = p_restaurant_id) then
        raise exception 'Ресторан % не существует', p_restaurant_id;
    end if;
    if not exists (select 1 from product_category where product_category_id = p_product_category_id) then
        raise exception 'Категория блюд % не существует', p_product_category_id;
    end if;

    insert into product (restaurant_id, product_category_id, product_name, price,
                         rating, status, description, photo_url)
    values (p_restaurant_id, p_product_category_id, p_name, p_price,
            p_rating, p_status, p_description, p_photo_url);
end;
$$;

create procedure erase_test_data()
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    delete from review;
    delete from payment;
    delete from order_structure;
    delete from "order";
    delete from courier_pay;
    delete from product;
    delete from restaurant;
    delete from product_category;
    delete from client_address;
    delete from client;
    delete from courier;
    delete from address;
end;
$$;

create procedure courier_salary()
language plpgsql set search_path to gadzhiev_food, exts as $$
declare
    v_month date := date_trunc('month', current_date)::date;
begin
    with deliveries as (
        select c.courier_id, c.coefficient, coalesce(sum(o.commission), 0) as commission_sum
        from courier c
        left join "order" o on o.courier_id = c.courier_id
            and o.status = 'доставлен'
            and o.order_timestamp >= v_month
            and o.order_timestamp < v_month + interval '1 month'
        group by c.courier_id, c.coefficient
    )
    insert into courier_pay (year, month, courier_id, amount, coefficient_used)
    select extract(year from v_month)::int, extract(month from v_month)::int,
           d.courier_id,
           round(d.commission_sum * coalesce(cp.coefficient_used, d.coefficient), 2),
           coalesce(cp.coefficient_used, d.coefficient)
    from deliveries d
    left join courier_pay cp on cp.courier_id = d.courier_id
        and cp.year = extract(year from v_month)
        and cp.month = extract(month from v_month)
    on conflict (year, month, courier_id) do update set amount = excluded.amount;

    with deliveries as (
        select courier_id, count(*) as cnt
        from "order"
        where status = 'доставлен'
          and order_timestamp >= v_month
          and order_timestamp < v_month + interval '1 month'
        group by courier_id
    )
    update courier c set coefficient = case
        when d.cnt > 500 then 0.5
        when d.cnt > 250 then 0.3
        when d.cnt > 150 then 0.2
        else 0.1
    end
    from (select c.courier_id, coalesce(d.cnt, 0) as cnt
          from courier c left join deliveries d using (courier_id)) d
    where c.courier_id = d.courier_id and c.status <> 'уволен';
end;
$$;

create procedure insert_test_data(value int)
language plpgsql set search_path to gadzhiev_food, exts as $$
declare
    v_clients uuid[] := '{}';
    v_couriers uuid[] := '{}';
    v_categories uuid[] := '{}';
    v_restaurants uuid[] := '{}';
    v_addresses uuid[] := '{}';
    v_products uuid[] := '{}';
    v_prices numeric[] := '{}';
    v_id uuid;
    v_client uuid;
    v_courier uuid;
    v_order uuid;
    v_restaurant uuid;
    v_address uuid;
    v_entity uuid;
    v_type review_entity_type;
    v_status order_status;
    v_courier_status courier_status;
    v_month date;
    v_first_month date := (date_trunc('month', current_date) - interval '5 months')::date;
    v_start timestamp;
    v_end timestamp;
    v_created timestamp;
    v_delivered timestamp;
    v_amount numeric(12,2);
    v_total numeric(12,2);
    v_price numeric(12,2);
    v_phone text;
    v_coefficient numeric(3,2);
    v_count bigint;
    v_commissions numeric;
    v_idx int;
    v_product_1 int;
    v_product_2 int;
    v_client_idx int;
    v_courier_idx int;
    v_quantity int;
    v_streets text[] := array['Садовая', 'Лесная', 'Центральная', 'Молодёжная',
        'Зелёная', 'Школьная', 'Новая', 'Полевая', 'Победы', 'Октябрьская'];
begin
    if value is null or value < 1 then
        raise exception 'value должен быть положительным целым числом';
    end if;

    for i in 1..value loop
        -- Уникальный логин и телефон; при совпадении телефона повторяем выбор.
        loop
            v_id := exts.uuid_generate_v4();
            v_phone := '+7' || (9000000000 + floor(random() * 1000000000)::bigint)::text;
            insert into client (client_id, login, password, phone_number)
            values (v_id, 'client_' || v_id::text, md5(random()::text), v_phone)
            on conflict do nothing returning client_id into v_client;
            exit when found;
        end loop;
        v_clients := array_append(v_clients, v_client);

        v_id := exts.uuid_generate_v4();
        if i = 1 then
            v_courier_status := (enum_range(null::courier_status))[1];
        elsif i % 5 = 0 then
            v_courier_status := (enum_range(null::courier_status))[4];
        else
            v_courier_status := (enum_range(null::courier_status))[1 + floor(random() * 3)::int];
        end if;

        insert into courier (courier_id, fio, phone_number, status, hire_date, dismissal_date)
        values (v_id, 'Курьер ' || left(v_id::text, 8),
            '+7' || (9000000000 + floor(random() * 1000000000)::bigint)::text,
            v_courier_status, v_first_month,
            case when v_courier_status = 'уволен' then current_date end);
        v_couriers := array_append(v_couriers, v_id);

        v_id := exts.uuid_generate_v4();
        insert into product_category (product_category_id, product_category_name)
        values (v_id, 'Категория ' || left(v_id::text, 8));
        v_categories := array_append(v_categories, v_id);
    end loop;

    -- Первые value адресов предназначены ресторанам, следующие 4*value — клиентам.
    for i in 1..(5 * value) loop
        loop
            v_id := exts.uuid_generate_v4();
            insert into address (address_id, street, house_number, apartment_office)
            values (v_id, v_streets[1 + floor(random() * cardinality(v_streets))::int],
                (1 + floor(random() * 250)::int)::text,
                case when i > value or random() >= 0.5
                     then (1 + floor(random() * 500)::int)::text end)
            on conflict do nothing returning address_id into v_address;
            exit when found;
        end loop;
        v_addresses := array_append(v_addresses, v_address);
    end loop;

    for i in 1..value loop
        v_id := exts.uuid_generate_v4();
        insert into restaurant (restaurant_id, restaurant_name, address_id, description,
                                work_start, work_end, company_details, status)
        values (v_id, 'Ресторан ' || left(v_id::text, 8), v_addresses[i], 'Ресторан доставки',
            time '09:00', time '22:00', 'Тестовые реквизиты ' || left(v_id::text, 12),
            (enum_range(null::restaurant_status))[1 + floor(random() * 2)::int]);
        v_restaurants := array_append(v_restaurants, v_id);

        for j in 1..4 loop
            insert into client_address(client_id, address_id)
            values (v_clients[i], v_addresses[value + (i - 1) * 4 + j]);
        end loop;

        for j in 1..5 loop
            v_id := exts.uuid_generate_v4();
            v_price := 500 + floor(random() * 1301)::int;
            insert into product(product_id, product_name, product_category_id, price,
                                restaurant_id, photo_url, status, description)
            values (v_id, 'Блюдо ' || left(v_id::text, 8),
                v_categories[1 + floor(random() * value)::int], v_price, v_restaurants[i],
                case when random() < 0.5 then 'https://example.com/' || v_id::text || '.jpg' end,
                (enum_range(null::product_status))[1 + floor(random() * 3)::int],
                'Описание блюда');
            v_products := array_append(v_products, v_id);
            v_prices := array_append(v_prices, v_price);
        end loop;
    end loop;

    for i in 1..value loop
        v_restaurant := v_restaurants[i];

        for j in 1..5 loop
            v_idx := (i - 1) * 5 + j;
            v_client_idx := 1 + floor(random() * value)::int;
            v_client := v_clients[v_client_idx];
            v_address := v_addresses[value + (v_client_idx - 1) * 4 + 1 + floor(random() * 4)::int];
            v_courier_idx := 1 + floor(random() * value)::int;
            v_courier := v_couriers[v_courier_idx];

            -- Большинство заказов доставлены. Остальные статусы также встречаются.
            if j <= 4 then
                v_status := (enum_range(null::order_status))[4];
            else
                v_status := (enum_range(null::order_status))[1 + floor(random() * 5)::int];
            end if;
            if v_status <> 'доставлен' and v_courier_idx % 5 = 0 then
                v_courier := v_couriers[1];
            end if;

            v_month := (v_first_month + ((v_idx - 1) % 6) * interval '1 month')::date;
            v_start := v_month::timestamp;
            v_end := least(v_start + interval '1 month' - interval '1 second', localtimestamp);
            v_created := v_start + random() * (v_end - v_start);
            v_delivered := case when v_status = 'доставлен'
                then least(v_created + interval '45 minutes', v_end) end;

            v_product_1 := (i - 1) * 5 + j;
            v_product_2 := (i - 1) * 5 + (j % 5) + 1;
            v_quantity := 1 + floor(random() * 3)::int;
            v_amount := v_prices[v_product_1] * v_quantity + v_prices[v_product_2];

            insert into "order" (courier_id, client_id, address_id, restaurant_id,
                order_timestamp, delivery_timestamp, order_amount, status, description)
            values (v_courier, v_client, v_address, v_restaurant,
                v_created, v_delivered, v_amount, v_status, 'Тестовый заказ')
            returning order_id, total_amount into v_order, v_total;

            insert into order_structure (order_id, product_id, quantity) values
                (v_order, v_products[v_product_1], v_quantity),
                (v_order, v_products[v_product_2], 1);

            -- Распределение BR-11.7: одна успешная попытка на каждый заказ.
            insert into payment (order_id, pay_type, amount, transaction_number,
                                 transaction_timestamp, status)
            values (v_order, (enum_range(null::payment_type))[1 + floor(random() * 3)::int],
                v_total, exts.uuid_generate_v4()::text, v_created,
                (enum_range(null::payment_status))[1]);

            v_type := (enum_range(null::review_entity_type))[1 + (v_idx - 1) % 3];
            v_entity := case v_type
                when 'блюдо' then v_products[v_product_1]
                when 'ресторан' then v_restaurant
                else v_order end;

            insert into review (client_id, review_timestamp, entity_id, entity_type,
                order_id, description, rating)
            values (v_client, coalesce(v_delivered, v_created), v_entity, v_type,
                v_order, 'Тестовый отзыв', 1 + floor(random() * 5)::int);
        end loop;
    end loop;

    -- Для новых курьеров: рассчитываем каждый месяц по порядку.
    -- Ранее сгенерированные строки не изменяем.
    foreach v_courier in array v_couriers loop
        v_coefficient := 0.1;
        for m in 0..5 loop
            v_month := (v_first_month + m * interval '1 month')::date;
            select count(*), coalesce(sum(commission), 0) into v_count, v_commissions
            from "order"
            where courier_id = v_courier and status = 'доставлен'
              and order_timestamp >= v_month
              and order_timestamp < v_month + interval '1 month';

            insert into courier_pay(year, month, courier_id, amount, coefficient_used)
            values (extract(year from v_month)::int, extract(month from v_month)::int,
                v_courier, round(v_commissions * v_coefficient, 2), v_coefficient);

            if m < 5 or exists (
                select 1 from courier where courier_id = v_courier and status <> 'уволен'
            ) then
                v_coefficient := case
                    when v_count > 500 then 0.5
                    when v_count > 250 then 0.3
                    when v_count > 150 then 0.2
                    else 0.1 end;
            end if;
        end loop;
        update courier set coefficient = v_coefficient where courier_id = v_courier;
    end loop;
end;
$$;
