set search_path to gadzhiev_food, exts;

create function get_statistic()
returns table (restaurant_name varchar, best_product_name varchar,
               total_amount numeric, avg_amount numeric, best_user varchar)
language sql set search_path to gadzhiev_food, exts as $$
    with delivered as materialized (
        select order_id, restaurant_id, client_id, total_amount
        from "order" where status = 'доставлен'
    ), restaurant_totals as (
        select restaurant_id, sum(total_amount) as total_amount,
               avg(total_amount) as avg_amount
        from delivered group by restaurant_id
    ), product_counts as (
        select d.restaurant_id, os.product_id, sum(os.quantity) as quantity
        from delivered d join order_structure os using (order_id)
        group by d.restaurant_id, os.product_id
    ), best_products as (
        select distinct on (restaurant_id) restaurant_id, product_id
        from product_counts
        order by restaurant_id, quantity desc, random()
    ), client_counts as (
        select restaurant_id, client_id, count(*) as cnt
        from delivered group by restaurant_id, client_id
    ), best_clients as (
        select distinct on (restaurant_id) restaurant_id, client_id
        from client_counts
        order by restaurant_id, cnt desc, random()
    )
    select r.restaurant_name, p.product_name,
           coalesce(rt.total_amount, 0), rt.avg_amount, c.login
    from restaurant r
    left join restaurant_totals rt using (restaurant_id)
    left join best_products bp using (restaurant_id)
    left join product p on p.product_id = bp.product_id
    left join best_clients bc on bc.restaurant_id = r.restaurant_id
    left join client c on c.client_id = bc.client_id;
$$;

create view how_much_money as
with recursive order_months as (
    select date_trunc('month', order_timestamp)::date as month_start,
           sum(order_amount) as sum_no_commission,
           sum(total_amount) as sum_with_commission
    from "order" where status = 'доставлен'
    group by date_trunc('month', order_timestamp)::date
), bounds as (
    select min(month_start) as first_month, max(month_start) as last_month
    from order_months
), months(month_start) as (
    select first_month from bounds where first_month is not null
    union all
    select (m.month_start + interval '1 month')::date
    from months m cross join bounds b
    where m.month_start < b.last_month
), salaries as (
    select make_date(year, month, 1) as month_start, sum(amount) as courier_pay
    from courier_pay group by year, month
), amounts as (
    select m.month_start,
           coalesce(o.sum_no_commission, 0) as sum_no_commission,
           coalesce(o.sum_with_commission, 0) as sum_with_commission,
           coalesce(o.sum_with_commission, 0) - coalesce(o.sum_no_commission, 0) as commission,
           coalesce(s.courier_pay, 0) as courier_pay
    from months m left join order_months o using (month_start)
    left join salaries s using (month_start)
), report as (
    select *, lag(commission) over (order by month_start) as prev_commission
    from amounts
)
select to_char(month_start, 'YYYY-MM') as year_month,
       sum_no_commission, sum_with_commission, commission, prev_commission,
       commission - prev_commission as commission_diff, courier_pay,
       commission - courier_pay as net_profit
from report
order by month_start;
