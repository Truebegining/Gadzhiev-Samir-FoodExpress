create schema gadzhiev_food;
set search_path to gadzhiev_food, exts;

create type restaurant_status as enum ('активен', 'неактивен');
create type product_status as enum ('доступно', 'нет_в_наличии', 'архив');
create type courier_status as enum ('свободен', 'занят', 'на_доставке', 'уволен');
create type order_status as enum ('создан', 'готовится', 'в_доставке', 'доставлен', 'отменён');
create type order_pay_status as enum ('ожидает', 'оплачен', 'ошибка');
create type payment_status as enum ('успех', 'ошибка', 'в_обработке');
create type payment_type as enum ('карта', 'наличные', 'безнал');
create type review_entity_type as enum ('блюдо', 'ресторан', 'заказ');

create table client (
    client_id uuid primary key default exts.uuid_generate_v4(),
    login varchar(80) not null unique,
    password char(32) not null check (password ~ '^[0-9a-f]{32}$'),
    phone_number char(12) not null unique
);

create table address (
    address_id uuid primary key default exts.uuid_generate_v4(),
    street varchar(100) not null,
    house_number varchar(20) not null,
    apartment_office varchar(20),
    unique nulls not distinct (street, house_number, apartment_office)
);

create table client_address (
    client_id uuid references client(client_id),
    address_id uuid references address(address_id),
    primary key (client_id, address_id)
);

create table restaurant (
    restaurant_id uuid primary key default exts.uuid_generate_v4(),
    restaurant_name varchar(120) not null,
    address_id uuid not null unique references address(address_id),
    description text not null,
    work_start time not null,
    work_end time not null,
    company_details text not null,
    rating numeric(3,2) check (rating between 0 and 5),
    status restaurant_status not null,
    check (work_end > work_start)
);

create table courier (
    courier_id uuid primary key default exts.uuid_generate_v4(),
    fio varchar(120) not null,
    phone_number char(12) not null,
    status courier_status not null,
    hire_date date not null,
    dismissal_date date,
    coefficient numeric(3,2) not null default 0.1 check (coefficient between 0.1 and 0.5),
    check (status <> 'уволен' or dismissal_date is not null),
    check (dismissal_date >= hire_date)
);

create table courier_pay (
    year int check (year > 0),
    month int check (month between 1 and 12),
    courier_id uuid references courier(courier_id),
    amount numeric(14,2) not null check (amount >= 0),
    coefficient_used numeric(3,2) not null check (coefficient_used between 0.1 and 0.5),
    primary key (year, month, courier_id)
);

create table product_category (
    product_category_id uuid primary key default exts.uuid_generate_v4(),
    product_category_name varchar(100) not null
);

create table product (
    product_id uuid primary key default exts.uuid_generate_v4(),
    product_name varchar(120) not null,
    product_category_id uuid not null references product_category(product_category_id),
    price numeric(12,2) not null check (price >= 0),
    restaurant_id uuid not null references restaurant(restaurant_id),
    photo_url text,
    rating numeric(3,2) check (rating between 0 and 5),
    status product_status not null,
    description text not null
);

create table "order" (
    order_id uuid primary key default exts.uuid_generate_v4(),
    courier_id uuid not null references courier(courier_id),
    client_id uuid not null references client(client_id),
    address_id uuid not null references address(address_id),
    restaurant_id uuid not null references restaurant(restaurant_id),
    order_timestamp timestamp not null,
    delivery_timestamp timestamp,
    order_amount numeric(12,2) not null check (order_amount >= 0),
    commission numeric(12,2) generated always as (round(order_amount * 0.10, 2)) stored,
    total_amount numeric(12,2) generated always as
        (order_amount + round(order_amount * 0.10, 2)) stored,
    status order_status not null,
    pay_status order_pay_status not null default 'ожидает',
    description text not null,
    foreign key (client_id, address_id) references client_address(client_id, address_id),
    unique (order_id, client_id),
    check (total_amount >= 1000),
    check (status <> 'доставлен' or delivery_timestamp is not null),
    check (delivery_timestamp >= order_timestamp)
);

create table payment (
    payment_id uuid primary key default exts.uuid_generate_v4(),
    order_id uuid not null references "order"(order_id),
    pay_type payment_type not null,
    amount numeric(12,2) not null,
    transaction_number varchar(120) not null unique,
    transaction_timestamp timestamp not null,
    status payment_status not null
);

create unique index payment_one_success
    on payment(order_id) where status = 'успех';

create table order_structure (
    order_id uuid references "order"(order_id),
    product_id uuid references product(product_id),
    quantity numeric(12,3) not null check (quantity > 0),
    primary key (order_id, product_id)
);

create table review (
    review_id uuid primary key default exts.uuid_generate_v4(),
    client_id uuid not null references client(client_id),
    review_timestamp timestamp not null,
    entity_id uuid not null,
    entity_type review_entity_type not null,
    order_id uuid not null references "order"(order_id),
    description text not null,
    photo_url text,
    rating numeric(3,2) not null check (rating between 1 and 5),
    foreign key (order_id, client_id) references "order"(order_id, client_id),
    unique (order_id, entity_type, entity_id)
);
