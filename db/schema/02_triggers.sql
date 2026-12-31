set search_path to gadzhiev_food, exts;

-- Проверка состава заказа без дублирования restaurant_id в позициях.
create function check_order_structure() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if tg_op <> 'INSERT' then
        if tg_op = 'DELETE' or
           (old.order_id, old.product_id) is distinct from (new.order_id, new.product_id) then
            if exists (select 1 from review
                       where order_id = old.order_id and entity_id = old.product_id
                         and entity_type = 'блюдо') then
                raise exception 'Нельзя удалить блюдо из заказа, на который есть отзыв';
            end if;
        end if;
    end if;
    if tg_op = 'DELETE' then
        return old;
    end if;

    if not exists (
        select 1 from "order" o join product p on p.restaurant_id = o.restaurant_id
        where o.order_id = new.order_id and p.product_id = new.product_id
    ) then
        raise exception 'Блюдо должно принадлежать ресторану заказа';
    end if;
    return new;
end;
$$;

create trigger order_structure_check
before insert or update or delete on order_structure
for each row execute function check_order_structure();

-- Заказ и его позиции можно добавлять в одной транзакции.
create function check_order_not_empty() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
declare
    v_order_id uuid;
begin
    if tg_table_name = 'order' then
        v_order_id := new.order_id;
    else
        v_order_id := old.order_id;
    end if;
    if exists (select 1 from "order" where order_id = v_order_id)
       and not exists (select 1 from order_structure where order_id = v_order_id) then
        raise exception 'Заказ должен содержать хотя бы одну позицию';
    end if;
    return null;
end;
$$;

create constraint trigger order_not_empty
after insert on "order" deferrable initially deferred
for each row execute function check_order_not_empty();

create constraint trigger order_structure_not_empty
after update or delete on order_structure deferrable initially deferred
for each row execute function check_order_not_empty();

-- Смена ресторана у уже заказанного блюда нарушила бы BR-7.3.
create function check_product_restaurant() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if new.restaurant_id is distinct from old.restaurant_id and exists (
        select 1 from order_structure os join "order" o using (order_id)
        where os.product_id = old.product_id and o.restaurant_id <> new.restaurant_id
    ) then
        raise exception 'Блюдо уже входит в заказы другого ресторана';
    end if;
    return new;
end;
$$;

create trigger product_restaurant_check
before update of restaurant_id on product
for each row execute function check_product_restaurant();

-- При изменении шапки заказа сохраняем согласованность его дочерних записей.
create function check_order_update() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if new.restaurant_id is distinct from old.restaurant_id and (
        exists (select 1 from order_structure os join product p using (product_id)
                where os.order_id = new.order_id and p.restaurant_id <> new.restaurant_id)
        or exists (select 1 from review where order_id = new.order_id
                   and entity_type = 'ресторан' and entity_id <> new.restaurant_id)
    ) then
        raise exception 'Новый ресторан не соответствует составу заказа или отзывам';
    end if;
    if new.total_amount is distinct from old.total_amount and exists (
        select 1 from payment where order_id = new.order_id and amount <> new.total_amount
    ) then
        raise exception 'Сумма оплаты должна совпадать с общей суммой заказа';
    end if;
    return null;
end;
$$;

create trigger order_update_check
after update of restaurant_id, order_amount on "order"
for each row execute function check_order_update();

create function check_payment_amount() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if not exists (select 1 from "order" where order_id = new.order_id
                   and total_amount = new.amount) then
        raise exception 'Сумма оплаты должна совпадать с общей суммой заказа';
    end if;
    return new;
end;
$$;

create trigger payment_amount_check
before insert or update on payment
for each row execute function check_payment_amount();

-- Агрегированный статус вычисляется даже при прямом обновлении заказа.
create function set_order_pay_status() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    select case
        when count(*) filter (where status = 'успех') > 0 then 'оплачен'::order_pay_status
        when count(*) = 0 or count(*) filter (where status = 'в_обработке') > 0
            then 'ожидает'::order_pay_status
        else 'ошибка'::order_pay_status
    end
    into new.pay_status
    from payment where order_id = new.order_id;
    return new;
end;
$$;

create trigger order_pay_status_check
before insert or update of pay_status on "order"
for each row execute function set_order_pay_status();

create function refresh_order_pay_status() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if tg_op <> 'DELETE' then
        update "order" set pay_status = pay_status where order_id = new.order_id;
    end if;
    if tg_op <> 'INSERT' then
        if tg_op = 'DELETE' or old.order_id is distinct from new.order_id then
            update "order" set pay_status = pay_status where order_id = old.order_id;
        end if;
    end if;
    return null;
end;
$$;

create trigger payment_status_change
after insert or update or delete on payment
for each row execute function refresh_order_pay_status();

-- entity_id является полиморфной ссылкой: проверяем его по типу объекта.
create function check_review_entity() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    case new.entity_type
        when 'блюдо' then
            if not exists (select 1 from order_structure
                           where order_id = new.order_id and product_id = new.entity_id) then
                raise exception 'Отзыв возможен только на заказанное блюдо';
            end if;
        when 'ресторан' then
            if not exists (select 1 from "order"
                           where order_id = new.order_id and restaurant_id = new.entity_id) then
                raise exception 'Отзыв возможен только на ресторан заказа';
            end if;
        when 'заказ' then
            if new.entity_id <> new.order_id then
                raise exception 'Отзыв должен относиться к указанному заказу';
            end if;
    end case;
    return new;
end;
$$;

create trigger review_entity_check
before insert or update on review
for each row execute function check_review_entity();

create function rating_change() returns trigger
language plpgsql set search_path to gadzhiev_food, exts as $$
begin
    if tg_op <> 'INSERT' then
        if old.entity_type = 'блюдо' then
            update product p set rating = (select round(avg(rating), 2) from review
                where entity_type = 'блюдо' and entity_id = old.entity_id)
            where p.product_id = old.entity_id;
        elsif old.entity_type = 'ресторан' then
            update restaurant r set rating = (select round(avg(rating), 2) from review
                where entity_type = 'ресторан' and entity_id = old.entity_id)
            where r.restaurant_id = old.entity_id;
        end if;
    end if;

    if tg_op <> 'DELETE' then
        if new.entity_type = 'блюдо' then
            update product p set rating = (select round(avg(rating), 2) from review
                where entity_type = 'блюдо' and entity_id = new.entity_id)
            where p.product_id = new.entity_id;
        elsif new.entity_type = 'ресторан' then
            update restaurant r set rating = (select round(avg(rating), 2) from review
                where entity_type = 'ресторан' and entity_id = new.entity_id)
            where r.restaurant_id = new.entity_id;
        end if;
    end if;
    return null;
end;
$$;

create trigger review_rating_change
after insert or update or delete on review
for each row execute function rating_change();
